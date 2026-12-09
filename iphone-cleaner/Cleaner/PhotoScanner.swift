import Photos
import UIKit

struct ScannedAsset: Identifiable, Hashable {
    let asset: PHAsset
    let bytes: Int64
    var id: String { asset.localIdentifier }
}

struct DuplicateGroup: Identifiable {
    /// Oldest first. `assets[0]` is the copy we keep.
    let assets: [ScannedAsset]
    var id: String { assets[0].id }
    var keeper: ScannedAsset { assets[0] }
    var extras: ArraySlice<ScannedAsset> { assets.dropFirst() }
}

private struct ScanResult {
    var screenshots: [ScannedAsset] = []
    var largeVideos: [ScannedAsset] = []
    var duplicateGroups: [DuplicateGroup] = []
}

@MainActor
final class PhotoScanner: ObservableObject {
    enum Phase: Equatable { case idle, denied, scanning(Double), done }

    static let largeVideoThreshold: Int64 = 100 * 1_000_000 // 100 MB

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var screenshots: [ScannedAsset] = []
    @Published private(set) var largeVideos: [ScannedAsset] = []
    @Published private(set) var duplicateGroups: [DuplicateGroup] = []
    @Published var lastError: String?

    var screenshotBytes: Int64 { screenshots.reduce(0) { $0 + $1.bytes } }
    var largeVideoBytes: Int64 { largeVideos.reduce(0) { $0 + $1.bytes } }
    var duplicateBytes: Int64 {
        duplicateGroups.reduce(0) { sum, g in sum + g.extras.reduce(0) { $0 + $1.bytes } }
    }

    func requestAccessAndScan() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            phase = .denied
            return
        }
        await scan()
    }

    func scan() async {
        if case .scanning = phase { return }
        phase = .scanning(0)
        let result = await Task.detached(priority: .userInitiated) { [weak self] in
            PhotoScanner.performScan { p in
                Task { @MainActor in
                    guard let self, case .scanning = self.phase else { return }
                    self.phase = .scanning(p)
                }
            }
        }.value
        screenshots = result.screenshots
        largeVideos = result.largeVideos
        duplicateGroups = result.duplicateGroups
        phase = .done
    }

    /// Moves the assets to Recently Deleted. iOS shows its own confirmation dialog.
    func delete(_ ids: Set<String>) async {
        guard !ids.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
            screenshots.removeAll { ids.contains($0.id) }
            largeVideos.removeAll { ids.contains($0.id) }
            duplicateGroups = duplicateGroups.compactMap { g in
                let left = g.assets.filter { !ids.contains($0.id) }
                return left.count > 1 ? DuplicateGroup(assets: left) : nil
            }
        } catch {
            // The user tapping "Don't Allow" in the system dialog also lands here.
            lastError = error.localizedDescription
        }
    }

    // MARK: - Scanning (off the main thread)

    nonisolated private static func performScan(progress: @escaping (Double) -> Void) -> ScanResult {
        var result = ScanResult()

        // Screenshots: use the built-in smart album.
        if let album = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum, subtype: .smartAlbumScreenshots, options: nil).firstObject {
            let fetch = PHAsset.fetchAssets(in: album, options: newestFirst())
            fetch.enumerateObjects { asset, _, _ in
                result.screenshots.append(ScannedAsset(asset: asset, bytes: fileSize(of: asset)))
            }
        }

        // Large videos.
        let videos = PHAsset.fetchAssets(with: .video, options: newestFirst())
        videos.enumerateObjects { asset, _, _ in
            let size = fileSize(of: asset)
            if size >= largeVideoThreshold {
                result.largeVideos.append(ScannedAsset(asset: asset, bytes: size))
            }
        }
        result.largeVideos.sort { $0.bytes > $1.bytes }

        // Duplicates: perceptual hash (dHash) + identical pixel dimensions.
        let oldestFirst = PHFetchOptions()
        oldestFirst.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let images = PHAsset.fetchAssets(with: .image, options: oldestFirst)
        let total = max(images.count, 1)

        let manager = PHImageManager.default()
        let opts = PHImageRequestOptions()
        opts.isSynchronous = true
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = false // don't download iCloud originals just to hash them

        struct Key: Hashable { let hash: UInt64; let w: Int; let h: Int }
        var buckets: [Key: [PHAsset]] = [:]
        var order: [Key] = []

        images.enumerateObjects { asset, index, _ in
            autoreleasepool {
                if let h = dHash(asset, manager: manager, options: opts) {
                    let key = Key(hash: h, w: asset.pixelWidth, h: asset.pixelHeight)
                    if buckets[key] == nil { order.append(key) }
                    buckets[key, default: []].append(asset)
                }
            }
            if index % 50 == 0 { progress(Double(index) / Double(total)) }
        }

        for key in order {
            guard let group = buckets[key], group.count > 1 else { continue }
            result.duplicateGroups.append(DuplicateGroup(
                assets: group.map { ScannedAsset(asset: $0, bytes: fileSize(of: $0)) }))
        }
        progress(1)
        return result
    }

    nonisolated private static func newestFirst() -> PHFetchOptions {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return o
    }

    /// Sum of all stored resources (e.g. photo + paired Live Photo video + edits).
    /// "fileSize" is an undocumented-but-widely-used key; returns 0 if Apple removes it.
    nonisolated static func fileSize(of asset: PHAsset) -> Int64 {
        PHAssetResource.assetResources(for: asset).reduce(Int64(0)) { sum, r in
            sum + ((r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
        }
    }

    /// 64-bit difference hash from a 9x8 grayscale thumbnail.
    nonisolated private static func dHash(_ asset: PHAsset, manager: PHImageManager,
                                          options: PHImageRequestOptions) -> UInt64? {
        var cg: CGImage?
        manager.requestImage(for: asset, targetSize: CGSize(width: 64, height: 64),
                             contentMode: .aspectFill, options: options) { image, _ in
            cg = image?.cgImage
        }
        guard let cg else { return nil }

        var pixels = [UInt8](repeating: 0, count: 9 * 8)
        let drawn = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: 9, height: 8,
                                      bitsPerComponent: 8, bytesPerRow: 9,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 9, height: 8))
            return true
        }
        guard drawn else { return nil }

        var hash: UInt64 = 0
        for row in 0..<8 {
            for col in 0..<8 {
                hash <<= 1
                if pixels[row * 9 + col] < pixels[row * 9 + col + 1] { hash |= 1 }
            }
        }
        return hash
    }
}
