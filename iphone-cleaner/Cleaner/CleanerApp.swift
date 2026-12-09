import SwiftUI

@main
struct CleanerApp: App {
    @StateObject private var scanner = PhotoScanner()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(scanner)
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            StorageView()
                .tabItem { Label("Storage", systemImage: "internaldrive") }
            PhotosView()
                .tabItem { Label("Photos", systemImage: "photo.on.rectangle") }
            TipsView()
                .tabItem { Label("Tips", systemImage: "lightbulb") }
        }
    }
}

extension Int64 {
    var formattedBytes: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
