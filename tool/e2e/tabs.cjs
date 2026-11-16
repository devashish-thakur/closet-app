// Tab-switching check: after every switch exactly one tab's header is visible.
const { chromium } = require('playwright');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 390, height: 844 } });
  await p.goto('http://127.0.0.1:8099/'); await sleep(4000);
  await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await sleep(600);
  await p.getByText('Explore with sample clothes').click(); await sleep(1500);
  const tabs = { Closet: 'My closet', Outfits: 'Why this works', Shop: 'Shop looks', Profile: 'Your colours' };
  const order = ['Profile', 'Closet', 'Shop', 'Outfits', 'Closet', 'Profile', 'Shop', 'Closet', 'Outfits', 'Profile', 'Outfits', 'Shop'];
  let bad = 0;
  for (const t of order) {
    await p.getByRole('button', { name: t }).last().click(); await sleep(500);
    for (const [k, h] of Object.entries(tabs)) {
      const vis = await p.evaluate((h) => Array.from(document.querySelectorAll('flt-semantics')).some((e) => ((e.getAttribute('aria-label') || '') + ' ' + (e.textContent || '')).includes(h)), h);
      if ((k === t) !== vis) { bad++; console.log(`on ${t}: "${h}" visible=${vis}`); }
    }
  }
  console.log(bad ? `FAIL ${bad}` : 'tabs ok');
  await b.close();
})();
