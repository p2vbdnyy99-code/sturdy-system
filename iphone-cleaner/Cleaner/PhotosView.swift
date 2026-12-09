import Photos
import SwiftUI

struct PhotosView: View {
    @EnvironmentObject private var scanner: PhotoScanner

    var body: some View {
        NavigationStack {
            List {
                switch scanner.phase {
                case .idle:
                    Section {
                        Button("Scan photo library") { Task { await scanner.requestAccessAndScan() } }
                    } footer: {
                        Text("Nothing is deleted without your review and iOS's own confirmation.")
                    }
                case .denied:
                    Section {
                        Text("Photo access is off. Turn it on in Settings → Privacy & Security → Photos → Cleaner.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                case .scanning(let p):
                    Section {
                        ProgressView(value: p) { Text("Scanning… \(Int(p * 100))%") }
                    }
                case .done:
                    Section {
                        NavigationLink {
                            DuplicatesView()
                        } label: {
                            row("Duplicates", "square.on.square",
                                "\(scanner.duplicateGroups.count) groups", scanner.duplicateBytes)
                        }
                        NavigationLink {
                            AssetPickerView(title: "Screenshots", items: scanner.screenshots)
                        } label: {
                            row("Screenshots", "camera.viewfinder",
                                "\(scanner.screenshots.count) items", scanner.screenshotBytes)
                        }
                        NavigationLink {
                            AssetPickerView(title: "Large videos", items: scanner.largeVideos)
                        } label: {
                            row("Large videos", "video",
                                "\(scanner.largeVideos.count) over 100 MB", scanner.largeVideoBytes)
                        }
                    } footer: {
                        Text("Deleted items stay in Photos → Recently Deleted for 30 days. Empty it there to free the space now.")
                    }
                    Section {
                        Button("Rescan") { Task { await scanner.scan() } }
                    }
                }
            }
            .navigationTitle("Photos")
            .alert("Couldn't delete", isPresented: Binding(
                get: { scanner.lastError != nil }, set: { if !$0 { scanner.lastError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scanner.lastError ?? "")
            }
        }
    }

    private func row(_ title: String, _ icon: String, _ detail: String, _ bytes: Int64) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            VStack(alignment: .trailing) {
                Text(bytes.formattedBytes).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Generic grid picker (screenshots, videos)

struct AssetPickerView: View {
    @EnvironmentObject private var scanner: PhotoScanner
    let title: String
    let items: [ScannedAsset]
    @State private var selected = Set<String>()
    @State private var deleting = false

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 2)]

    var body: some View {
        let live = items.filter { stillListed($0.id) }
        let selectedBytes = live.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.bytes }

        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(live) { item in
                    SelectableThumbnail(item: item, isSelected: selected.contains(item.id))
                        .onTapGesture { toggle(item.id) }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            Button(selected.count == live.count && !live.isEmpty ? "Deselect all" : "Select all") {
                selected = selected.count == live.count ? [] : Set(live.map(\.id))
            }
        }
        .safeAreaInset(edge: .bottom) {
            DeleteBar(count: selected.count, bytes: selectedBytes, busy: deleting) {
                deleting = true
                await scanner.delete(selected)
                selected = selected.filter(stillListed)
                deleting = false
            }
        }
    }

    private func stillListed(_ id: String) -> Bool {
        scanner.screenshots.contains { $0.id == id } || scanner.largeVideos.contains { $0.id == id }
    }

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}

// MARK: - Duplicates

struct DuplicatesView: View {
    @EnvironmentObject private var scanner: PhotoScanner
    @State private var selected = Set<String>()
    @State private var initialized = false
    @State private var deleting = false

    var body: some View {
        let all = scanner.duplicateGroups.flatMap(\.extras)
        let selectedBytes = all.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.bytes }

        List(scanner.duplicateGroups) { group in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    SelectableThumbnail(item: group.keeper, isSelected: false, badge: "Keep")
                        .frame(width: 100, height: 100)
                    ForEach(group.extras) { item in
                        SelectableThumbnail(item: item, isSelected: selected.contains(item.id))
                            .frame(width: 100, height: 100)
                            .onTapGesture {
                                if selected.contains(item.id) { selected.remove(item.id) }
                                else { selected.insert(item.id) }
                            }
                    }
                }
            }
        }
        .navigationTitle("Duplicates")
        .overlay {
            if scanner.duplicateGroups.isEmpty {
                ContentUnavailableView("No duplicates", systemImage: "checkmark.circle")
            }
        }
        .onAppear {
            // Pre-select every copy except the oldest one in each group.
            if !initialized { selected = Set(all.map(\.id)); initialized = true }
        }
        .safeAreaInset(edge: .bottom) {
            DeleteBar(count: selected.count, bytes: selectedBytes, busy: deleting) {
                deleting = true
                await scanner.delete(selected)
                let remaining = Set(scanner.duplicateGroups.flatMap(\.extras).map(\.id))
                selected = selected.intersection(remaining)
                deleting = false
            }
        }
    }
}

// MARK: - Shared pieces

struct DeleteBar: View {
    let count: Int
    let bytes: Int64
    let busy: Bool
    let action: () async -> Void

    var body: some View {
        Button(role: .destructive) {
            Task { await action() }
        } label: {
            Group {
                if busy { ProgressView() }
                else { Text(count == 0 ? "Select items" : "Delete \(count) (\(bytes.formattedBytes))") }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .disabled(count == 0 || busy)
        .padding()
        .background(.bar)
    }
}

struct SelectableThumbnail: View {
    let item: ScannedAsset
    let isSelected: Bool
    var badge: String? = nil

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(AssetThumbnail(asset: item.asset))
            .clipped()
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Color.white, isSelected ? Color.red : Color.black.opacity(0.3))
                    .padding(4)
                    .opacity(badge == nil ? 1 : 0)
            }
            .overlay(alignment: .bottomLeading) {
                Text(badge ?? item.bytes.formattedBytes)
                    .font(.caption2.bold())
                    .padding(.horizontal, 4)
                    .background(badge == nil ? Color.black.opacity(0.5) : Color.green)
                    .foregroundStyle(.white)
                    .padding(4)
            }
            .contentShape(Rectangle())
    }
}

struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemFill)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: asset.localIdentifier) { image = await Self.load(asset) }
    }

    private static func load(_ asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat // handler is called exactly once
            o.resizeMode = .fast
            o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 240, height: 240),
                contentMode: .aspectFill, options: o
            ) { image, _ in cont.resume(returning: image) }
        }
    }
}
