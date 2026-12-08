const assert = require('node:assert/strict');
const fs = require('node:fs');
(async () => {
  const source = fs.readFileSync('../../packages/liveforge_ui/assets/js/theme.js', 'utf8');
  const theme = await import('data:text/javascript;base64,' + Buffer.from(source).toString('base64'));
  let saved = 'invalid';
  globalThis.localStorage = {getItem: () => saved, setItem: (_, value) => { saved = value; }};
  const host = {dataset: {}};
  assert.equal(theme.restoreAccent(host), 'neutral');
  assert.equal(host.dataset.accent, 'neutral');
  assert.equal(theme.applyAccent(host, 'crimson'), 'crimson');
  const listeners = new Map();
  const select = {value: '', addEventListener: (name, fn) => listeners.set(name, fn), removeEventListener: (name, fn) => {if (listeners.get(name) === fn) listeners.delete(name);}};
  const hook = {el: {closest: () => host, querySelector: () => select}};
  theme.ThemePicker.mounted.call(hook);
  select.value = 'silver'; listeners.get('change')();
  assert.equal(host.dataset.accent, 'silver'); assert.equal(saved, 'silver');
  select.value = 'neutral'; theme.ThemePicker.updated.call(hook); assert.equal(select.value, 'silver');
  theme.ThemePicker.destroyed.call(hook); assert.equal(listeners.size, 0);
  globalThis.localStorage = {getItem: () => {throw Error('denied');}, setItem: () => {throw Error('denied');}};
  assert.equal(theme.restoreAccent(host), 'neutral');
  theme.ThemePicker.mounted.call(hook); select.value = 'emerald'; listeners.get('change')();
  assert.equal(host.dataset.accent, 'emerald'); theme.ThemePicker.destroyed.call(hook);
  const css = fs.readFileSync('../../packages/liveforge_ui/assets/css/themes.css', 'utf8');
  const luminance = color => {
    const v = color.match(/[a-f\d]{2}/gi).map(x => parseInt(x, 16) / 255).map(x => x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4);
    return v[0] * 0.2126 + v[1] * 0.7152 + v[2] * 0.0722;
  };
  const ratio = (a, b) => {const x = luminance(a), y = luminance(b); return (Math.max(x,y)+0.05)/(Math.min(x,y)+0.05);};
  const rules = [...css.matchAll(/^[^\n]+\[data-accent=(\w+)\]\{([^}]+)\}/gm)].filter(([, , body]) => body.includes("--surface:"));
  assert.equal(rules.length, 10);
  for (const [, key, body] of rules) {
    const vars = Object.fromEntries([...body.matchAll(/--([\w-]+):(#[a-f\d]{6}|#[a-f\d]{3})(?=;|$)/gi)].map(([, name, value]) => [name, value.length === 4 ? '#' + [...value.slice(1)].map(c => c+c).join('') : value]));
    if (vars.primary) assert.ok(ratio(vars['primary-ink'], vars.primary) >= 4.5, `${key}: primary contrast`);
    for (const [fg, bg] of [['accent-ink','accent'], ['accent','surface'], ['text','surface'], ['muted','surface']]) assert.ok(ratio(vars[fg], vars[bg]) >= 4.5, `${key}: ${fg}/${bg} contrast ${ratio(vars[fg], vars[bg])}`);
  }
  // Both pickers follow the host, including when storage is blocked and a picker remounts.
  const makeSelect = () => { const handlers = new Map(); return { value: '', handlers, addEventListener: (name, fn) => handlers.set(name, fn), removeEventListener: (name, fn) => { if (handlers.get(name) === fn) handlers.delete(name); } }; };
  const a = makeSelect(), b = makeSelect();
  const shared = {dataset: {}, querySelectorAll: () => [a, b]};
  const makeHook = select => ({el: {closest: () => shared, querySelector: () => select}});
  const first = makeHook(a), second = makeHook(b);
  theme.ThemePicker.mounted.call(first);
  a.value = 'crimson'; a.handlers.get('change')();
  theme.ThemePicker.mounted.call(second);
  assert.equal(shared.dataset.accent, 'crimson'); assert.equal(b.value, 'crimson');
  b.value = 'eclipse'; b.handlers.get('change')();
  assert.equal(a.value, 'eclipse'); assert.equal(shared.dataset.accent, 'eclipse');
  // A parent patch may remove the host attribute; recover the last valid value.
  delete shared.dataset.accent;
  theme.ThemePicker.updated.call(first);
  assert.equal(shared.dataset.accent, 'eclipse');
  theme.ThemePicker.destroyed.call(first); theme.ThemePicker.destroyed.call(second);
  console.log('Theme lifecycle and palette contrast checks passed.');
})().catch(error => { console.error(error); process.exitCode = 1; });
