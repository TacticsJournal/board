import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

import { agentImportSource, decodeAgentImport } from '../src/agent-import.ts'

const rules = readFileSync(new URL('../public/_redirects', import.meta.url), 'utf8')
  .split('\n').filter(line => line && !line.startsWith('#'))

test('every short link fits the Cloudflare Pages line limit and opens a board', async () => {
  for (const rule of rules) {
    assert.ok(rule.length <= 1000, `${rule.slice(0, 40)} is ${rule.length} characters`)
    const [from, to, status] = rule.split(' ')
    assert.match(from, /^\/b\/[a-z0-9-]+$/)
    assert.equal(status, '302')
    const source = agentImportSource(new URL(to, 'https://board.tacticsjournal.com') as unknown as Location)
    assert.equal(source?.kind, 'board')
    assert.equal((await decodeAgentImport(source!.value)).boardCount, 1)
  }
})

test('the futsal post link opens its board', async () => {
  const rule = rules.find(line => line.startsWith('/b/futsal-overload '))!
  const draft = await decodeAgentImport(rule.split(' ')[1].split('#board=')[1])
  assert.equal(draft.name, 'Futsal 4-0 overload')
})
