// Writes what the website's own code makes of some boards, for the iOS app's
// tests to compare themselves with. Run after changing how boards are read,
// moved between pitches, played or linked to:
//   npm run ios:fixtures
import { readFileSync, writeFileSync } from 'node:fs'
import { migrate } from '../src/types.ts'
import { frameAt, migrateProject, projectDuration, exportAspect, documentScene } from '../src/projects.ts'
import { remapObjects } from '../src/pitch-map.ts'
import { createProjectImportUrl, createBoardImportUrl } from '../src/agent-import.ts'
import { PITCHES } from '../src/pitches.ts'

const folder = new URL('../ios/BoardTests/Fixtures/', import.meta.url)
const library = JSON.parse(readFileSync(new URL('library.json', folder), 'utf8'))
const plain = value => JSON.parse(JSON.stringify(value))
const raw = library.projects[0]
const scene = raw.boards[0].scene

const node = (x, y, more) => ({ x, y, ...more })
const odd = {
  version: 4, board: { w: 800, h: 618 }, pitch: 'nowhere', dark: true, future: { kept: 1 },
  arrowLegend: { solid: ' Pass ', dashed: '' }, match: { home: 'ARS', showTeams: true },
  objects: [
    { id: 'a', type: 'player', x: '12', y: 40, r: 900, color: 'red', label: 12, name: 'x'.repeat(300), facing: 725 },
    { id: 'b', type: 'arrow', x1: 10, y1: 20, x2: 90, y2: 70, dash: 'wavy', width: 99, head: true },
    { id: 'c', type: 'arrow', x1: 0, y1: 0, mx: 5, my: 5, x2: 50, y2: 50, points: [node(0, 0), node(20, 30, { c: 'round' }), node(50, 50)] },
    { id: 'd', type: 'box', shape: 'outline', x: 10, y: 10, w: 90, h: 60, rotation: -30, fill: '#ABC', opacity: 4 },
    { id: 'e', type: 'box', shape: 'custom', x: 10, y: 10, w: 90, h: 60, corners: [node(10, 10), node(100, 10), node(60, 70, { c: 'smooth' })] },
    { id: 'f', type: 'text', x: 1, y: 2, text: 'Hi\nthere', size: 400, rotation: 12 },
    { id: 'g', type: 'marker', x: 100, y: 100, w: 54, name: 'Ode' },
    { id: 'h', type: 'goal', x: 100, y: 100, size: 55, variant: 'small', rotation: 90 },
    { id: 'i', type: 'cone', x: 5, y: 5 }, { id: 'j', type: 'ball', x: 6, y: 6, size: 1 },
    { id: 'k', type: 'spaceship', x: 5, y: 5 }, null,
  ],
}
const scenes = [scene, odd, { ...odd, pitch: 'live', board: { w: 800, h: 450 } }, { ...scene, pitch: 'training', paper: 'grass' }]

const sizes = { player: 13, name: 18, arrow: 4.5, measure: 3, text: 22 }
const small = { player: 8, name: 12, arrow: 3, measure: 2, text: 16 }
const start = migrate(scene)
const moves = []
for (const to of PITCHES.filter(p => !p.live)) {
  const there = remapObjects(start.objects, 'pitch', start.board.h, to.id, to.boardH, () => 'copy', { from: sizes, to: small })
  const back = remapObjects(there, to.id, to.boardH, 'pitch', start.board.h, () => 'copy', { from: small, to: sizes })
  moves.push({ to: to.id, h: to.boardH, there, back })
}

const films = ['move', 'dissolve', 'cut'].map(style => {
  const project = migrateProject({ ...raw, boards: raw.boards.map(b => ({ ...b, link: { dur: 1200, ease: 'in-out', style } })) })
  const total = projectDuration(project)
  const frames = []
  for (let ms = 0; ms <= total; ms += 130) {
    const f = frameAt(project, ms)
    frames.push({ ms, index: f.index, view: f.view, objects: f.scene.objects, noteAlpha: f.noteAlpha, blend: f.blend?.alpha ?? null })
  }
  return { project, total, aspect: exportAspect(project), frames }
})

const links = {}
const keep = scope => async (_url, init) => {
  links[scope] = JSON.parse(init.body).payload
  return new Response(JSON.stringify({ id: 'A'.repeat(22) }), { status: 201 })
}
const { id, name, updated, ...document } = plain(films[0].project)
try { await createProjectImportUrl('Film', document, 'https://board.tacticsjournal.com', keep('project')) } catch (e) { if (!links.project) throw e }
const one = { ...document, boards: document.boards.slice(0, 1) }
try { await createBoardImportUrl('One', one, 'data:image/jpeg;base64,/9j/', 'https://board.tacticsjournal.com', keep('board')) } catch (e) { if (!links.board) throw e }

writeFileSync(new URL('website.json', folder), `${JSON.stringify({
  scenes: scenes.map(raw => ({ raw, read: plain(migrate(plain(raw))) })), moves: plain(moves), films: plain(films), links,
})}\n`)
