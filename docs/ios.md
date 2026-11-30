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

## TestFlight

```bash
ios/alpha               # build main and upload it for internal testers
ios/beta                # the same, then beta review and every external tester group
ios/alpha upload:false  # only build it, into a temporary folder; beta takes it too
ios/alpha branch:NAME   # build another branch instead, without merging it
```

It works the way Divernote's `ios/alpha` and `ios/beta` do. Run it in a terminal, because it asks for the signing keychain's password. It builds what is on GitHub, in a temporary worktree, whatever the local checkout looks like. The build number is the branch's commit count; if App Store Connect already has it, the export raises it past the latest upload. `BUILD_NUMBER=… ios/alpha` overrides it. The version is `MARKETING_VERSION` in `ios/project.yml`; run `npm run ios:project` after changing it.

What to Test is `ios/fastlane/what-to-test.txt`, plus a line for each merge that touched `ios/` since the last upload.

The archive is built unsigned and signed on export, so it needs no registered device. Signing uses the Apple Distribution certificate in Divernote's `divernote-signing.keychain` and an App Store profile named **Board**.

The upload goes through `board-upload`, so the App Store Connect key never leaves its root-only file in `/etc/agent-secrets`, the one `divernote-upload` reads. It only accepts a `com.tacticsjournal.board` build in `~/board-builds`.

Set up once:

1. On developer.apple.com, register the App ID if it isn't there: Identifiers → + → App IDs → App, Explicit bundle ID `com.tacticsjournal.board`, with no extra capabilities.
2. Make the profile: Profiles → + → App Store Connect → `com.tacticsjournal.board` → the Apple Distribution certificate. Name it `Board`, download it and double-click it.
3. In App Store Connect, create an iOS app record for `com.tacticsjournal.board`. Its name must be free on the App Store; the name under the icon stays Board.
4. In that app's TestFlight tab, add an internal group with automatic distribution and add the testers.
5. Install the upload command: `sudo ios/upload-broker/install-upload`. Run it again when `board-upload` changes.
6. For `ios/beta`, add an external tester group in TestFlight. The first external build waits for Beta App Review.

Internal builds skip Beta App Review. Builds expire after 90 days.

## App Store details

- `PrivacyInfo.xcprivacy` lists what Feedback and Copy link send. Update it, and the App Store privacy answers, when that changes.
- The app has no accounts and no purchases. Every feature is free.
- The App Store listing is not set up yet.
