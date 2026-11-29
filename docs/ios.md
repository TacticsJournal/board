# iOS app

Board ships to iPhone and iPad as a Capacitor app. The Xcode project in `ios/` wraps the hosted bundle from `dist/`.

## Build and run

You need Xcode and Node 24.

```bash
npm install
npm run ios:sync   # vite build, then copy dist/ into the Xcode project
npm run ios:open   # open the project in Xcode, then pick a device and Run
```

`npm run ios:run` builds and launches on a connected device or simulator from the terminal.

Run `npm run ios:sync` after every web change. The app does not load the website; it runs the copy bundled at sync time.

## What differs in the app

`src/native.ts` exposes `IS_NATIVE_APP`.

- **Exports.** The app has no downloads. PNG, GIF, video, project images and JSON backups open the iOS share sheet, which offers Save Image, Save to Files and AirDrop.
- **Copy link and Feedback.** The app's page is `capacitor://localhost`, which has no server and which Tactics Journal's servers do not accept requests from. `boardFetch` sends these natively, as the hosted Board, and links point to `board.tacticsjournal.com`. Use it, with `BOARD_ORIGIN`, for any new call to Tactics Journal.
- **Screen edges.** `body.nativeApp` styles keep the board, export and playback clear of the status bar, whose text follows Board's theme.
- **Purchases.** There are none. Every feature is free, and the app has no accounts.

## App Store details

- `Info.plist` says why the app uses the camera and adds to Photos. iOS ends an app that uses either without saying why.
- `PrivacyInfo.xcprivacy` lists what Feedback and Copy link send. Update it, and the App Store privacy answers, when that changes.
- The app icon is the ring mark, 1024px with no transparency. The launch screen is a plain background that follows light and dark mode.

## Not done yet

- Signing and TestFlight. These need an App ID and an App Store Connect record for `com.tacticsjournal.board`.
- Checks on a real iPhone and iPad: taking a photo, saving to Photos, video export and turning an iPad.
