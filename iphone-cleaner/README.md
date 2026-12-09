# Cleaner (iOS)

A cleanup app for iPhone (built for the iPhone 14 Pro; it runs on iOS 17 or later) that only does what iOS actually permits.

## What it does
| Tab | Feature |
|---|---|
| Storage | Shows used and free device storage, totals what can be reclaimed in Photos, and clears **this app's own** cache |
| Photos | Finds duplicate photos (perceptual hash with matching pixel size, keeps the oldest copy), screenshots, and videos over 100 MB. You review the items in a grid, delete them, and iOS confirms the deletion |
| Tips | Step-by-step manual cleanup for the things no app can do: offloading apps, Safari data, Messages, Recently Deleted |

## What it cannot do (iOS sandbox)
No App Store app can clear another app's cache, "System Data", or "Other" storage.
Apps that claim to "boost" or "clean junk" on iPhone are clearing only their own sandbox
or your photos. This app says so plainly in its own interface.

## Build & install (requires a Mac)
1. Install Xcode, then run `brew install xcodegen`.
2. In this folder, run `xcodegen` and then `open Cleaner.xcodeproj`.
3. Under Signing & Capabilities, choose your Apple ID team and change the bundle ID from `com.example.cleaner` to something unique.
4. Plug in the iPhone and enable Developer Mode (Settings → Privacy & Security). Then press Run.

With a free Apple ID, the app expires after 7 days on the device. A paid developer account ($99/yr) removes that limit and allows TestFlight and the App Store.

## Notes
- Deleted photos go to **Recently Deleted** for 30 days. Space is freed only once you empty that album.
- File sizes come from `PHAssetResource`'s `fileSize` key. The key is undocumented but widely used. If Apple removes it, sizes will show as 0 KB and deletion will still work.
- Duplicate detection matches an exact 64-bit dHash plus identical dimensions, so it can group near-identical burst shots or plain black frames. Review the results before deleting. The oldest copy in each group is never selected.
- The duplicate scan doesn't download iCloud-only originals, so photos stored only in iCloud may be skipped.
