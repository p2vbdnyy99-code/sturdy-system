import SwiftUI

/// Things only you can do: iOS gives no app access to other apps' data.
struct TipsView: View {
    private let tips: [(String, String, String)] = [
        ("See what's using space", "chart.bar",
         "Settings → General → iPhone Storage. Apps are sorted by size."),
        ("Offload unused apps", "arrow.down.app",
         "In iPhone Storage, tap an app → Offload App. It frees the app's size but keeps its data."),
        ("Clear an app's cache", "trash",
         "iOS has no per-app cache button. Delete and reinstall the app, or use its own in-app 'clear cache' option (common in messaging, browser and streaming apps)."),
        ("Safari", "safari",
         "Settings → Apps → Safari → Clear History and Website Data."),
        ("Old messages", "message",
         "Settings → Apps → Messages → Keep Messages → 30 Days. Also review Large Attachments in iPhone Storage → Messages."),
        ("Recently Deleted", "trash.slash",
         "Photos → Albums → Recently Deleted → Select → Delete All. Photo deletions don't free space until this is emptied."),
        ("Downloaded media", "arrow.down.circle",
         "Remove downloaded songs, podcasts, and offline videos inside Music, Podcasts, and streaming apps."),
        ("iCloud Photos", "icloud",
         "Settings → [your name] → iCloud → Photos → Optimize iPhone Storage keeps full-size originals in iCloud."),
    ]

    var body: some View {
        NavigationStack {
            List(tips, id: \.0) { tip in
                VStack(alignment: .leading, spacing: 4) {
                    Label(tip.0, systemImage: tip.1).font(.headline)
                    Text(tip.2).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Manual cleanup")
        }
    }
}
