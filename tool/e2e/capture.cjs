// The hands-free try-on photo, with a fake camera that shows a full-body photo.
// usage: node tool/e2e/capture.cjs <outfit picture> <camera feed .y4m>
const { chromium } = require('playwright');
const OUT = process.env.OUT || 'e2e-out'; require('fs').mkdirSync(OUT, { recursive: true });
const [look, feed] = process.argv.slice(2);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch({ args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream', `--use-file-for-fake-video-capture=${feed}`] });
  const ctx = await b.newContext({ viewport: { width: 390, height: 844 }, permissions: ['camera'] });
  const p = await ctx.newPage();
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
  await p.getByRole('button', { name: 'Try it on' }).click(); await sleep(1000);
  const t0 = Date.now();
  await p.getByText('Take the photo').click();
  // live: the clothes follow the person; the photo is taken by itself once the pose holds
  const shown = p.getByRole('img', { name: /You wearing/ });
  for (let i = 0; i < 24 && !(await shown.count()); i++) { await sleep(1500); await p.screenshot({ path: `${OUT}/c3_live${String(i).padStart(2, '0')}.png` }); }
  console.log(await shown.count() ? `photo taken by itself and tried on after ${Math.round((Date.now() - t0) / 1000)} s` : 'no try-on picture yet');
  await sleep(2000); await p.screenshot({ path: `${OUT}/c4_tryon.png` });
  // the clothes in the photo are worked out in the background; the picture then covers them
  await p.getByText('Fitting to your photo…').waitFor({ state: 'hidden', timeout: 180000 }).catch(() => {});
  await sleep(4000); await p.screenshot({ path: `${OUT}/c5_fitted.png` });
  console.log('fitted after', Math.round((Date.now() - t0) / 1000), 's');
  console.log('errors', JSON.stringify(errs.slice(0, 8)));
  await b.close();
})();
