// Look from a picture, then try it on a full-body photo — with the real models, in the browser.
// usage: node tool/e2e/tryon.cjs <outfit picture> <full-body photo>
const { chromium } = require('playwright');
const OUT = process.env.OUT || 'e2e-out'; require('fs').mkdirSync(OUT, { recursive: true });
const [look, body] = process.argv.slice(2);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 390, height: 844 } });
  const errs = []; p.on('pageerror', (e) => errs.push(String(e))); p.on('console', (m) => { if (m.type() === 'error') errs.push(m.text()); });
  await p.goto('http://127.0.0.1:8099/'); await sleep(4000);
  await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await sleep(600);
  await p.getByText('Explore with sample clothes').click(); await sleep(1500);
  await p.getByRole('button', { name: 'Outfits' }).click(); await sleep(800);
  await p.getByText('Saved', { exact: true }).first().click(); await sleep(800);
  await p.screenshot({ path: `${OUT}/y1_saved.png` });
  await p.getByText('Add a look').click(); await sleep(800);
  await p.screenshot({ path: `${OUT}/y2_add.png` });
  const [fc] = await Promise.all([p.waitForEvent('filechooser'), p.getByText('Choose a picture').click()]);
  await fc.setFiles(look);
  let t0 = Date.now();
  await p.getByText('In this look').waitFor({ timeout: 600000 });
  console.log('look made in', Math.round((Date.now() - t0) / 1000), 's');
  await sleep(1500); await p.screenshot({ path: `${OUT}/y3_look.png` });
  await p.getByRole('button', { name: 'Try it on' }).click(); await sleep(1000);
  await p.screenshot({ path: `${OUT}/y4_intro.png` });
  const [fc2] = await Promise.all([p.waitForEvent('filechooser'), p.getByText('Choose from your photos').click()]);
  await fc2.setFiles(body);
  t0 = Date.now();
  const anyway = p.getByText('Use it anyway'), shown = p.getByRole('img', { name: /You wearing/ });
  await Promise.race([anyway.waitFor({ timeout: 300000 }), shown.waitFor({ timeout: 300000 })]);
  if (await anyway.count()) { console.log('pose note:', (await p.getByText(/Clothes sit best/).first().textContent().catch(() => '')) || ''); await p.screenshot({ path: `${OUT}/y5_note.png` }); await anyway.click(); }
  await shown.waitFor({ timeout: 300000 });
  console.log('tried on in', Math.round((Date.now() - t0) / 1000), 's');
  await sleep(2500); await p.screenshot({ path: `${OUT}/y6_tryon.png` });
  await p.mouse.wheel(0, 700); await sleep(800); await p.screenshot({ path: `${OUT}/y7_tryon2.png` });
  console.log('errors', JSON.stringify(errs.slice(0, 8)));
  await b.close();
})();
