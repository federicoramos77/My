# App Store screenshots

The workflow covers seven English iPhone scenes. Use fresh simulator captures for an up-to-date listing. The PNGs in `iphone/` are the original reference set. The storefront opens with Mira’s chat, then shows personality, interests, the companion reveal, selfies, memories, and a second companion. Exported PNGs are opaque sRGB at 1320 × 2868, an [accepted large iPhone size](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).

## Export

From the repository root on macOS with Python 3.10 or later:

```sh
python3 -m venv /tmp/my-screenshots-venv
/tmp/my-screenshots-venv/bin/python -m pip install -r AppStore/screenshots/requirements.txt
/tmp/my-screenshots-venv/bin/python AppStore/screenshots/export.py --output ~/Desktop/my-iphone-en-US
```

The command above uses the reference captures. Pass `--source /path/to/new/captures` to export freshly captured UI. Choose a new output directory each time. Filenames follow the order in `store.json`. The same file controls the two-line headlines and palette. The exporter uses macOS Georgia by default. Pass `--font /path/to/Georgia.ttf` if the font is installed elsewhere.

## Refresh app UI

Use a dedicated iPhone simulator in portrait. The capture command installs the Debug build on the selected simulator and relaunches it once per scene. The existing `-AppStoreShot` launch mode uses the production SwiftUI screens with sample conversations and an in-memory data store. Select a fresh simulator to keep its app settings and launch state separate.

```sh
xcrun simctl list devices booted
SHOT_DEVICE=YOUR_BOOTED_IPHONE_UDID
xcodebuild -project My.xcodeproj -scheme My -configuration Debug \
  -destination "platform=iOS Simulator,id=$SHOT_DEVICE" \
  -derivedDataPath /tmp/my-screenshots-build CODE_SIGNING_ALLOWED=NO build

/tmp/my-screenshots-venv/bin/python AppStore/screenshots/capture.py \
  --udid "$SHOT_DEVICE" \
  --app /tmp/my-screenshots-build/Build/Products/Debug-iphonesimulator/My.app \
  --output /tmp/my-iphone-captures

/tmp/my-screenshots-venv/bin/python AppStore/screenshots/export.py \
  --source /tmp/my-iphone-captures --output ~/Desktop/my-iphone-en-US-refresh
```

Each launch confirms which fixture loaded before the capture script waits for the UI to settle. The capture folder is written only after all seven scenes succeed.

You can also replace individual source PNGs using the matching Xcode previews in `My/AppStorePreviews/iPhone/`. Use English and the full portrait canvas.

| Source PNG | Xcode preview |
| --- | --- |
| `01-personality.png` | AppStore – Personality |
| `02-interests.png` | AppStore – Interests |
| `03-persona-ready.png` | AppStore – Persona ready |
| `04-chat.png` | AppStore – Chat |
| `05-chat-selfie.png` | AppStore – Chat selfie |
| `06-memories.png` | AppStore – Memories |
| `07-chat-sol.png` | AppStore – Chat Sol |

Review every export for headline fit, readable chat, the intended photos, and unobstructed controls. Replace the corresponding captures in `iphone/` after review.

The export runs offline. Uploading or replacing screenshots in App Store Connect is a separate step.
