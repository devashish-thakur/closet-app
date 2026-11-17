// Look from a picture → its closet matches → try it on → plain background, in the browser with
// the real models. usage: node tool/e2e/looks.cjs <outfit picture> <full-body photo>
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
  await p.getByText('Add a look').click(); await sleep(800);
  const [fc] = await Promise.all([p.waitForEvent('filechooser'), p.getByText('Choose a picture').click()]);
  await fc.setFiles(look);
  await p.getByText('In this look').waitFor({ timeout: 600000 });
  await sleep(1200); await p.screenshot({ path: `${OUT}/l1_look.png` });
  await p.mouse.move(195, 500); await p.mouse.wheel(0, 1400); await sleep(1000);
  await p.screenshot({ path: `${OUT}/l2_recreate.png` });
  await p.getByRole('button', { name: 'Try it on' }).click(); await sleep(1000);
  const [fc2] = await Promise.all([p.waitForEvent('filechooser'), p.getByText('Choose from your photos').click()]);
  await fc2.setFiles(body);
  await p.getByRole('img', { name: /You wearing/ }).waitFor({ timeout: 300000 });
  await p.getByText('Fitting to your photo…').waitFor({ state: 'hidden', timeout: 180000 }).catch(() => {});
  await sleep(3000); await p.screenshot({ path: `${OUT}/l3_tryon.png` });
  await p.mouse.move(195, 500); await p.mouse.wheel(0, 900); await sleep(800);
  await p.getByText('Plain background').click(); await sleep(6000);
  await p.mouse.wheel(0, -900); await sleep(1500);
  await p.screenshot({ path: `${OUT}/l4_plain.png` });
  console.log('errors', JSON.stringify(errs.slice(0, 8)));
  await b.close();
})();
