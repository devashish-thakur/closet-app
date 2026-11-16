const { chromium } = require('playwright');
require('fs').mkdirSync(process.env.OUT || 'e2e-out', { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 390, height: 844 } });
  const errs = []; p.on('pageerror', (e) => errs.push(String(e))); p.on('console', (m) => { if (m.type() === 'error') errs.push(m.text()); });
  await p.goto('http://127.0.0.1:8099/'); await sleep(4000);
  await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await sleep(600);
  await p.getByText('Explore with sample clothes').click(); await sleep(1500);
  await p.getByRole('button', { name: 'Outfits' }).click(); await sleep(1000);
  await p.getByText('Why this works').click(); await sleep(1500);
  await p.screenshot({ path: (process.env.OUT || 'e2e-out') + '/why_share.png' });
  const dl = p.waitForEvent('download', { timeout: 8000 }).catch(() => null);
  await p.getByRole('button', { name: 'Share this outfit' }).click(); await sleep(2000);
  const d = await dl; if (d) { await d.saveAs((process.env.OUT || 'e2e-out') + '/shared.png'); console.log('downloaded', await d.suggestedFilename()); }
  await p.screenshot({ path: (process.env.OUT || 'e2e-out') + '/why_after.png' });
  console.log('errors', JSON.stringify(errs.slice(0, 5)));
  await b.close();
})();
