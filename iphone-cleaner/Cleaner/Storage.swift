import SwiftUI

struct StorageSnapshot {
    let total: Int64
    let available: Int64
    var used: Int64 { max(total - available, 0) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> StorageSnapshot? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]),
        let total = values.volumeTotalCapacity,
        let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return StorageSnapshot(total: Int64(total), available: available)
    }
}

/// Only this app's own cache. iOS does not let any app read or delete
/// another app's files.
enum AppCache {
    static var directories: [URL] {
        let fm = FileManager.default
        return fm.urls(for: .cachesDirectory, in: .userDomainMask) + [fm.temporaryDirectory]
    }

    static func size() -> Int64 {
        directories.reduce(0) { $0 + directorySize($1) }
    }

    static func clear() {
        URLCache.shared.removeAllCachedResponses()
        let fm = FileManager.default
        for dir in directories {
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for item in items { try? fm.removeItem(at: item) }
        }
    }

    private static func directorySize(_ dir: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in e {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

struct StorageView: View {
    @EnvironmentObject private var scanner: PhotoScanner
    @State private var snapshot = StorageSnapshot.current()
    @State private var cacheSize = AppCache.size()

    var body: some View {
        NavigationStack {
            List {
                Section("Device") {
                    if let s = snapshot {
                        Gauge(value: s.usedFraction) {
                            Text("\(s.used.formattedBytes) used of \(s.total.formattedBytes)")
                        }
                        .tint(s.usedFraction > 0.9 ? .red : .accentColor)
                        LabeledContent("Available", value: s.available.formattedBytes)
                    } else {
                        Text("Storage info unavailable")
                    }
                }

                Section {
                    LabeledContent("Duplicates", value: scanner.duplicateBytes.formattedBytes)
                    LabeledContent("Screenshots", value: scanner.screenshotBytes.formattedBytes)
                    LabeledContent("Large videos", value: scanner.largeVideoBytes.formattedBytes)
                } header: {
                    Text("Reclaimable in Photos")
                } footer: {
                    Text("Scan in the Photos tab. Deleted items go to Recently Deleted; empty it in the Photos app to actually free the space.")
                }

                Section {
                    LabeledContent("Cleaner's cache", value: cacheSize.formattedBytes)
                    Button("Clear Cleaner's cache") {
                        AppCache.clear()
                        refresh()
                    }
                } footer: {
                    Text("iOS doesn't let any app clear other apps' caches. See Tips for how to do that yourself.")
                }
            }
            .navigationTitle("Storage")
            .refreshable { refresh() }
            .onAppear { refresh() }
        }
    }

    private func refresh() {
        snapshot = StorageSnapshot.current()
        cacheSize = AppCache.size()
    }
}
