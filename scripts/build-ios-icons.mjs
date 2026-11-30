// Turns the website's inline icons into the JSON the iOS app draws them from.
// Run after changing src/icons.ts or the ICONS list in src/main.ts:
//   npm run ios:icons
import { readFileSync, writeFileSync } from 'node:fs'

const root = new URL('../', import.meta.url)
const read = path => readFileSync(new URL(path, root), 'utf8')
const out = {}

for (const [, name, body] of read('src/icons.ts').matchAll(/^ {2}'?([\w-]+)'?: `(.*)`,$/gm)) {
  out[name] = { w: name === 'skills' ? 16 : 24, h: name === 'skills' ? 16 : 24, body }
}

const main = read('src/main.ts')
const list = main.slice(main.indexOf('const ICONS = {'))
for (const [, name, kind, body] of list.slice(0, list.indexOf('\n}')).matchAll(/^ {2}(\w+): (svg|nodeIcon)\('(.*)'\),$/gm)) {
  // these are drawn without their own stroke, which the app supplies
  out[`ui.${name}`] = kind === 'svg' ? { w: 24, h: 24, line: 1.2, body } : { w: 26, h: 16, line: 1.6, body }
}

if (!out.cone || !out['ui.undo']) throw new Error('The icon lists in src have moved; update this script.')
writeFileSync(new URL('ios/Board/Resources/icons.json', root), `${JSON.stringify(out, null, 1)}\n`)
console.log(`Wrote ${Object.keys(out).length} icons`)
