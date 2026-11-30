# iOS app

Board for iPhone and iPad is a native app: SwiftUI controls around a canvas drawn with Core Graphics. It has no web view. It follows the website's layouts, and reads and writes the same boards, links and project files.

It needs iOS 17 or later.

## Build and run

Open `ios/Board.xcodeproj` in Xcode, pick a device and press Run. It needs no npm install.

The project file is generated from `ios/project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run `npm run ios:project` after adding, moving or removing a Swift file.

## How it is laid out

| Folder in `ios/Board` | What is there |
|---|---|
| `Model` | Boards, pitches and projects, how boards move between pitches, and playback. Matches `types.ts`, `pitch-map.ts` and `projects.ts`. Fields the app does not know are kept when it saves. |
| `State` | What is open, undo, saving and team search |
| `Canvas` | `Painter` draws the board, thumbnails, playback and exports. `CanvasView` handles touch, trackpad, keyboard and VoiceOver. |
| `UI` | The panels, sheets and screens |
| `Share` | PNG, GIF and video exports, links and project files |

Boards are kept in JSON files in the app's Application Support folder.

## What it shares with the website

- Pitches, equipment, fonts and the team list come straight from `assets/` and `public/`.
- Icons come from `src/icons.ts` and `src/main.ts`. Run `npm run ios:icons` after changing them.
- The app's tests compare it with the website's code. Run `npm run ios:fixtures` after changing how boards are read, moved between pitches, played or linked to. Then run the app's tests, and update the Swift code if they fail.

## Tests

Run them in Xcode with Product > Test, or:

```bash
xcodebuild -project ios/Board.xcodeproj -scheme Board -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

`BoardTests` covers the model, links, files and exports. `BoardUITests` uses the app by touch. Set `TEST_RUNNER_SHOTS` to a folder to keep a screenshot of each screen.

If `testLandscape` times out waiting for the screen to turn, restart the simulator and run it again. This has happened late in long runs on a busy Mac.

## Differences from the website

- Left out: My assets, stamps, importing several screenshots at once, the 3D view, Skills and extensions, and searching for more fonts. A board that has custom images keeps them, but the app does not draw them.
- The color picker has no eyedropper or color slots.
- Photos come from the photo library. There is no camera button.
- Each board has its own undo history.
- Project images are shared as separate PNGs, not a zip.
- Links to Board open in the browser. To open one in the app, paste it under Settings > Move to another device. Opening them straight in the app needs Associated Domains, which needs the signing team and a file on board.tacticsjournal.com.

## App Store details

- `PrivacyInfo.xcprivacy` lists what Feedback and Copy link send. Update it, and the App Store privacy answers, when that changes.
- The app has no accounts and no purchases. Every feature is free.
- Not set up yet: signing, TestFlight, and an App Store Connect record for `com.tacticsjournal.board`.
