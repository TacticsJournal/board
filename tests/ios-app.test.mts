import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import test from 'node:test'

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8')
const plist = read('ios/App/App/Info.plist')
const project = read('ios/App/App.xcodeproj/project.pbxproj')
const native = read('src/native.ts')
const css = read('src/styles.css')

test('the app runs on iPhone and iPad', () => {
  const families = [...project.matchAll(/TARGETED_DEVICE_FAMILY = "([^"]+)"/g)].map(match => match[1])
  assert.ok(families.length > 0)
  assert.ok(families.every(family => family === '1,2'))
})

test('taking a photo and saving an export each say why, or iOS ends the app', () => {
  for (const key of ['NSCameraUsageDescription', 'NSPhotoLibraryAddUsageDescription']) {
    assert.match(plist, new RegExp(`<key>${key}</key>\\s*<string>[^<]+</string>`), key)
  }
})

test('the privacy manifest ships in the app', () => {
  assert.ok(existsSync(new URL('../ios/App/App/PrivacyInfo.xcprivacy', import.meta.url)))
  const resources = project.slice(project.indexOf('/* Begin PBXResourcesBuildPhase section */'), project.indexOf('/* End PBXResourcesBuildPhase section */'))
  assert.match(resources, /PrivacyInfo\.xcprivacy in Resources/)
})

test('the app icon is a 1024px PNG with no transparency', () => {
  const png = readFileSync(new URL('../ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png', import.meta.url))
  assert.equal(png.readUInt32BE(16), 1024)
  assert.equal(png.readUInt32BE(20), 1024)
  // colour type 2 is RGB; 6 would carry an alpha channel, which the App Store refuses
  assert.equal(png[25], 2)
})

test('the app calls the hosted Board natively and links to it', () => {
  assert.match(native, /const HOSTED_BOARD = 'https:\/\/board\.tacticsjournal\.com'/)
  assert.match(native, /headers: \{ \.\.\.headers, Origin: HOSTED_BOARD \}/)
  assert.match(native, /BOARD_ORIGIN = IS_NATIVE_APP \? HOSTED_BOARD/)
})

test('screens that reach the top clear the status bar in the app only', () => {
  assert.match(css, /body\.nativeApp \.app,\nbody\.nativeApp \.expSheet,\nbody\.nativeApp \.seqPlayer \{ padding-top: env\(safe-area-inset-top\); \}/)
})
