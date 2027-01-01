import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

import { decodeAgentImport } from '../src/agent-import.ts'
import { mapPitchPoint } from '../src/pitch-map.ts'
import { PITCHES, pitchLines, pitchOrientation, pitchSurface } from '../src/pitches.ts'

// A published post links to a board on this court, with the whole board in the
// link. The id, height and surface below cannot move without breaking it.
const LINK = 'H4sIAAAAAAACE72VX2-bMBTFv0p19upU2ECgft1UaZM6TerepqpywGncOhhhJySr-O7TxSRN1T9PaxMp2NeXe38-PpBHbCE5Q92pZfheQ0JkP6_a_v6qW6bha-v9j-rK3eazSzA0aq0hcbkJXtmzbJacua3urFM1GGpXbda6CZCPMFRoOabNTlLevX_T1iroGpIXF2Ux5zwp5jxhWDjV1R7yz_OyY3jGwRBMsG-X3RrdE9IOMmHYj789ZJkkDCvILJ0PDL7Sjaasre68cQ1kNjWm4Iv01oRqdUQBw1qNgUes3LhDMKhe7eOIYteV62ghmVZO55V11UNMJQXiyK9cPyZNFEtlvY7h31qt_RQZGNziXlfhRCB1uzQ70mXfUjHVda4Hw45D8rJk2HNIkeUMOwEpSlJF0FLGsN5BirRkWO8hhRAM1abb0qGEbqOJz9O-vbOGtK2cdR0kvvDxA4be1GEFmZ7nDCutjjfS-Nr81ZBcDOwI2pvm7nVSMReRNM14JE0v5hOpKCJpyg-kPPtY0rvnki7cbjwiNc60tab1msDJvPnoMpEXo8_S6Bu6dC6oMJorYVgaa4mnVPQFg2tVZQL58zzLTxo_l-idziKP_k7z7L90fnjq2lq1111sk4u4P54zdJCj8gdxjyWtWmgbjTw989Pol_PjLkJw6yk0iV3G2TfjqRskrPIBRxySYUR4Bemw80K8RNKJSETyIUhLs-OvA_F5NAGno_hcIvGGRBcTUTH_VKJ4bG9AZXyC4p8r00JZe_JIxRmJVEQflYLBT5WGm4GhcYfXsjXNA73n6w3xJvSvoJWnRdPM3CZgGG6G4R_gOF_zVQcAAA'

const futsal = PITCHES.find(p => p.id === 'futsal')!

test('the futsal court is where published links expect it', () => {
  assert.equal(futsal.label, 'Futsal')
  assert.equal(futsal.boardH, 436)
  assert.equal(pitchOrientation('futsal'), 'horizontal')
  assert.deepEqual(pitchSurface('futsal'), { x: [{ min: 0.0375, max: 0.9625 }], y: { min: 0.06881, max: 0.91743 } })
  assert.ok(!futsal.hidden && !futsal.adminOnly, 'offered in the picker')
})

test('the art is the shape of the board', () => {
  const png = readFileSync(new URL(futsal.src))
  const [w, h] = [png.readUInt32BE(16), png.readUInt32BE(20)]
  assert.equal(Math.round(800 * h / w), futsal.boardH)
})

test('a published futsal link opens on the futsal court', async () => {
  const draft = await decodeAgentImport(LINK)
  assert.equal(draft.previewScene.pitch, 'futsal')
  assert.equal(draft.previewScene.board.h, 436)
  assert.equal(draft.boardCount, 1)
})

test('the snap lines are the drawn ones, and a board carries over by its touchlines', () => {
  const lines = pitchLines('futsal')!
  const { x: [sx], y: sy } = pitchSurface('futsal')
  assert.ok(Math.abs(lines.x[0] - sx.min * 800) < 0.1 && Math.abs(lines.x.at(-1)! - sx.max * 800) < 0.1)
  assert.ok(Math.abs(lines.y[0] - sy.min * 436) < 0.1 && Math.abs(lines.y.at(-1)! - sy.max * 436) < 0.1)
  const there = mapPitchPoint(400, 215, 'futsal', 436, 'pitch', 618)
  const back = mapPitchPoint(there.x, there.y, 'pitch', 618, 'futsal', 436)
  assert.ok(Math.abs(back.x - 400) < 0.01 && Math.abs(back.y - 215) < 0.01)
})
