const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');

const origin = 'http://127.0.0.1:4100';
const cwd = path.resolve(__dirname, '../apps/consumer_smoke');

async function waitForConsumer(server, serverError) {
  const deadline = Date.now() + 60_000;
  while (Date.now() < deadline) {
    if (serverError()) throw serverError();
    if (server.exitCode !== null || server.signalCode !== null) {
      throw new Error('The consumer exited before it was ready.');
    }
    const response = await fetch(origin, { signal: AbortSignal.timeout(1_000) }).catch(() => null);
    if (response?.ok && (await response.text()).includes('Independent consumer')) return;
    await delay(250);
  }
  throw new Error('The consumer did not become ready.');
}

async function main() {
  const server = spawn('mix', ['phx.server'], {
    cwd,
    env: { ...process.env, MIX_ENV: 'test' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let launchError;
  let serverLog = '';
  let browser;
  server.on('error', error => { launchError = error; });
  for (const stream of [server.stdout, server.stderr]) {
    stream.setEncoding('utf-8').on('data', chunk => {
      serverLog = (serverLog + chunk).slice(-8_000);
    });
  }
  try {
    await waitForConsumer(server, () => launchError);
    browser = await chromium.launch();
    const page = await browser.newPage();
    const pageErrors = [];
    page.on('pageerror', error => pageErrors.push(error.message));

    await page.goto(origin);
    await page.locator('[data-phx-main].phx-connected').waitFor({ state: 'attached' });
    await page.getByRole('button', { name: 'Increment' }).press('Enter');
    await page.waitForFunction(() => document.querySelector('#consumer-count')?.textContent.trim() === '1');
    const workers = page.getByRole('spinbutton', { name: 'Workers' });
    assert.equal(await workers.inputValue(), '4');
    const increase = page.getByRole('button', { name: 'Increase Workers' });
    await increase.press('Enter');
    assert.equal(await workers.inputValue(), '5', 'The packaged NumberStepper hook must handle keyboard activation.');
    assert.deepEqual(pageErrors, [], 'The consumer should load without browser exceptions.');
    console.log('PASS: keyboard activation of the packaged NumberStepper in Chromium.');
  } catch (error) {
    if (serverLog) console.error(serverLog);
    throw error;
  } finally {
    server.kill();
    await browser?.close();
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
