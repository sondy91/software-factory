const assert = require('node:assert/strict')
const fs = require('node:fs')
const vm = require('node:vm')
const source = fs.readFileSync('assets/message_clipboard.js', 'utf8').replace('export const MessageClipboard', 'globalThis.MessageClipboard')
let pending = [], timers = new Map(), nextTimer = 0, writes = []
const context = { navigator: { clipboard: { writeText(text) { writes.push(text); return new Promise((resolve, reject) => pending.push({resolve, reject})) } } }, setTimeout(fn) { const id = ++nextTimer; timers.set(id, fn); return id }, clearTimeout(id) { timers.delete(id) } }
vm.runInNewContext(source, context)
const feedback = {textContent: ''}, input = {value: 'current normalized text'}, button = {}
let listener
const el = {dataset: {}, contains: x => x === button, querySelector: s => s.includes('source') ? input : feedback, addEventListener: (_, f) => listener = f, removeEventListener: (_, f) => { assert.equal(f, listener); listener = null } }
const hook = {...context.MessageClipboard, el}
const click = () => listener({target: {closest: () => button}})
;(async () => {
  hook.mounted()
  let p = click(); assert.equal(writes.at(-1), input.value); pending.shift().resolve(); await p
  assert.equal(feedback.textContent, 'Message copied.'); assert.equal(timers.size, 1)
  p = click(); pending.shift().reject(Error('denied')); await p
  assert.match(feedback.textContent, /manually/); assert.equal(timers.size, 0)
  context.navigator.clipboard = null; await click(); assert.match(feedback.textContent, /manually/)
  context.navigator.clipboard = {writeText(text) { writes.push(text); return new Promise((resolve, reject) => pending.push({resolve, reject})) }}
  let old = click(); input.value = 'new current text'; let newer = click()
  pending.shift().resolve(); await old; assert.notEqual(feedback.textContent, 'Message copied.')
  pending.shift().resolve(); await newer; assert.equal(writes.at(-1), 'new current text'); assert.equal(feedback.textContent, 'Message copied.')
  p = click(); hook.updated(); pending.shift().resolve(); await p; assert.equal(feedback.textContent, ''); assert.equal(timers.size, 0)
  p = click(); hook.destroyed(); pending.shift().resolve(); await p; assert.equal(feedback.textContent, ''); assert.equal(listener, null); assert.equal(timers.size, 0)
  console.log('message clipboard stub checks passed')
})().catch(error => { console.error(error); process.exitCode = 1 })
