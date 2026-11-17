// Walks the Flutter web build like a user (semantics DOM), screenshots each screen.
const { chromium } = require('playwright');
require('fs').mkdirSync(process.env.OUT || 'e2e-out', { recursive: true });
const OUT = process.env.OUT || 'e2e-out';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1 });
  const errs = [];
  p.on('console', (m) => { if (m.type() === 'error') errs.push(m.text()); });
  p.on('pageerror', (e) => errs.push(String(e)));
  await p.goto('http://127.0.0.1:8099/', { waitUntil: 'load' });
  await sleep(4000);
  await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await sleep(800);
  let n = 0;
  const shot = async (name) => { await sleep(900); await p.screenshot({ path: `${OUT}/${String(++n).padStart(2, '0')}_${name}.png` }); };
  const tap = async (label, opts = {}) => {
    const loc = p.getByRole(opts.role || 'button', { name: label, exact: !!opts.exact }).first();
    try { await loc.click({ timeout: 4000 }); }
    catch { await p.getByText(label, { exact: !!opts.exact }).first().click({ timeout: 4000 }); }
    await sleep(700);
  };
  // the app keeps page names out of the address bar, so the browser's Back does nothing: use the
  // app's own back / close buttons (or Escape for a sheet)
  const back = async () => {
    const btn = p.getByRole('button', { name: /^(Back|Close|Cancel|Discard)/ }).first();
    if (await btn.count()) { await btn.click({ timeout: 3000 }).catch(() => {}); } else { await p.keyboard.press('Escape'); }
    await sleep(700);
  };
  await shot('welcome');
  await tap('Choose photos');
  await shot('setup');
  await back();
  await tap('Explore with sample clothes');
  await sleep(1500);
  if (process.env.DARK) { // walk the dark theme: Profile → Settings → Appearance: Dark
    await tap('Profile'); await tap('Settings'); await p.getByText('Dark', { exact: true }).first().click(); await sleep(800);
    await back(); await tap('Closet');
  }
  await shot('closet');
  await tap('Search closet'); await shot('search'); await back();
  await p.getByRole('button').filter({ hasText: /Oxford|tee|Tee|shirt/ }).first().click().catch(() => {});
  await shot('item');
  await tap('Edit item').catch(() => {}); await shot('edit'); await back(); await back();
  await tap(/^Outfits/); await shot('outfits_today');
  await tap('Why this works').catch(() => {}); await shot('why'); await back();
  await tap('Planner'); await shot('planner');
  await tap('Saved'); await shot('saved');
  await tap('Build an outfit'); await shot('builder'); await back();
  await tap(/^Shop/); await sleep(1500); await shot('shop');
  await p.getByText(/^Shop \d piece/).first().click().catch(() => {}); await sleep(800); await shot('look');
  await p.getByRole('button', { name: /₹/ }).first().click().catch(() => {}); await shot('product');
  await tap('Save to wishlist').catch(() => {});
  await p.getByText(/^Buy at/).first().click().catch(() => {}); await shot('handoff');
  await back(); await back(); await back();
  await tap(/^Profile/); await shot('profile');
  await tap('Notifications').catch(() => {}); await shot('notifications'); await back();
  await tap('Settings').catch(() => {}); await shot('settings'); await back();
  await tap('Wishlist & price alerts').catch(() => {}); await shot('wishlist'); await back();
  console.log('errors:', JSON.stringify(errs.slice(0, 10)));
  await b.close();
})();
