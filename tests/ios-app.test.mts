import assert from 'node:assert/strict'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import test from 'node:test'

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8')
const spec = read('ios/project.yml')
const plist = read('ios/Board/Info.plist')
const project = read('ios/Board.xcodeproj/project.pbxproj')

test('the app runs on iPhone and iPad', () => {
  const families = [...project.matchAll(/TARGETED_DEVICE_FAMILY = "?([^";]+)"?;/g)].map(match => match[1])
  assert.ok(families.length > 0)
  assert.ok(families.every(family => family === '1,2'))
  assert.match(spec, /PRODUCT_BUNDLE_IDENTIFIER: com\.tacticsjournal\.board/)
})

test('the app is native: no web view and no copy of the website', () => {
  const folder = new URL('../ios/Board/', import.meta.url)
  const swift = readdirSync(folder, { recursive: true }).map(String).filter(name => name.endsWith('.swift'))
  assert.ok(swift.length > 10)
  for (const name of swift) {
    assert.doesNotMatch(readFileSync(new URL(name, folder), 'utf8'), /import WebKit|WKWebView/, name)
    // a file added without `npm run ios:project` would be missing from the build
    assert.ok(project.includes(name.split('/').pop()!), `${name} is not in the Xcode project`)
  }
})

test('saving an export to Photos says why, or iOS ends the app', () => {
  assert.match(plist, /<key>NSPhotoLibraryAddUsageDescription<\/key>\s*<string>[^<]+<\/string>/)
})

test('the privacy manifest and the website artwork ship in the app', () => {
  assert.ok(existsSync(new URL('../ios/Board/Resources/PrivacyInfo.xcprivacy', import.meta.url)))
  const resources = project.slice(project.indexOf('/* Begin PBXResourcesBuildPhase section */'), project.indexOf('/* End PBXResourcesBuildPhase section */'))
  for (const name of ['PrivacyInfo.xcprivacy', 'icons.json', 'pitch_marked.jpeg', 'teams-index.json', 'LICENSE-icons']) {
    assert.ok(resources.includes(`${name} in Resources`), name)
  }
})

test('the app icon is a 1024px PNG with no transparency', () => {
  const png = readFileSync(new URL('../ios/Board/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png', import.meta.url))
  assert.equal(png.readUInt32BE(16), 1024)
  assert.equal(png.readUInt32BE(20), 1024)
  // colour type 2 is RGB; 6 would carry an alpha channel, which the App Store refuses
  assert.equal(png[25], 2)
})
