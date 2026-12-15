// Shared kit for the rehab mockups (docs/audit/mockups): phone frames,
// cards, rows, chips and buttons in the style of mockups 01-19. Renders
// HTML to PNG with Playwright. Synthetic data only.
const path = require('path');
const { chromium } = require('playwright');

const css = `
*{box-sizing:border-box}body{margin:0;background:#ececec;font-family:Inter,sans-serif;color:#1a1a1a}
.page{padding:56px 56px 48px}.h1{font-size:56px;font-weight:700;margin:0 0 12px}
.lead{font-size:24px;color:#555;line-height:1.55;max-width:1300px;margin:0 0 40px}
.cols{display:flex;gap:48px;align-items:flex-start}.col h3{font-size:24px;font-weight:600;margin:0 0 20px}
.phone{width:620px;background:#f4f4f4;border:14px solid #1d1d1d;border-radius:56px;padding:20px 28px 32px}
.status{display:flex;justify-content:space-between;font-weight:600;font-size:22px;padding:0 12px 18px}
.title{font-size:38px;font-weight:700;margin:6px 0 6px}.sub{font-size:22px;color:#666;margin:0 0 28px}
.card{background:#fff;border-radius:28px;margin:0 0 20px;overflow:hidden}
.new{outline:3px dashed #1f7a4d;outline-offset:-3px}
.cap{font-size:20px;letter-spacing:2px;color:#666;font-weight:600;padding:22px 24px 4px;text-transform:uppercase}
.row{display:flex;justify-content:space-between;align-items:center;gap:16px;padding:20px 24px;border-top:1px solid #e6e6e6}
.row:first-child,.cap+.row{border-top:none}.lbl{font-size:26px}.det{font-size:20px;color:#666;margin-top:4px;line-height:1.4}
.val{font-size:26px;font-weight:600;white-space:nowrap}.red{color:#c8102e}.green{color:#1f7a4d}.amber{color:#a86400}
.chip{font-size:20px;font-weight:600;padding:8px 18px;border-radius:999px;white-space:nowrap;background:#eee}
.chip.verify{background:#fdf3dd;color:#a86400;border:1px solid #f0d9a8}.chip.ok{background:#e3f3ea;color:#1f7a4d}
.btn{display:block;width:100%;min-height:64px;line-height:64px;text-align:center;border-radius:999px;font-size:24px;font-weight:600;margin:12px 0}
.primary{background:#c8102e;color:#fff}.secondary{background:#fff;border:2px solid #c8102e;color:#c8102e}
.disabled{background:#ddd;color:#888}
.field{padding:14px 24px;border-top:1px solid #e6e6e6}.field .k{font-size:19px;color:#666}.field .v{font-size:25px;margin-top:4px}
.input{border:2px solid #cfcfcf;border-radius:16px;padding:12px 16px;font-size:24px;margin-top:6px;background:#fff}
.note{font-size:20px;color:#555;line-height:1.5;padding:20px 24px}
.warn{border:2px solid #f0d9a8;background:#fffaf0}.okc{border:2px solid #bfe3cd;background:#f5fbf7}
.sheet{border-radius:28px 28px 0 0;background:#fff;padding:12px 0 20px;box-shadow:0 -6px 24px rgba(0,0,0,.12)}
.grab{width:80px;height:8px;border-radius:4px;background:#ccc;margin:0 auto 12px}
.foot{font-size:22px;color:#555;line-height:1.5;max-width:1500px;margin-top:40px}
.check{display:inline-block;width:26px;height:26px;border:2px solid #888;border-radius:6px;vertical-align:middle;margin-right:10px}
.check.on{background:#c8102e;border-color:#c8102e}
.thumb{width:96px;height:96px;border-radius:14px;background:#e9e2d0;display:flex;align-items:center;justify-content:center;font-size:18px;color:#7a6a40;font-weight:700}
`;

const phone = (inner) =>
  `<div class="phone"><div class="status"><span>9:41</span><span>●●●</span></div>${inner}</div>`;

function page({ title, lead, cols, foot }) {
  return `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body><div class="page">
<div class="h1">${title}</div><p class="lead">${lead}</p><div class="cols">
${cols.map((c) => `<div class="col"><h3>${c.label}</h3>${phone(c.body)}</div>`).join('')}
</div><div class="foot">${foot}</div></div></body></html>`;
}

async function render(html, file) {
  const browser = await chromium.launch();
  const p = await browser.newPage({ deviceScaleFactor: 1, viewport: { width: 800, height: 600 } });
  await p.setContent(html);
  const w = await p.evaluate(() => document.querySelector('.page').scrollWidth);
  await p.setViewportSize({ width: w + 20, height: 600 });
  await p.screenshot({ path: path.join(__dirname, 'mockups', file), fullPage: true });
  await browser.close();
}

module.exports = { page, render };
