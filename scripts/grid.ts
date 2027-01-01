/** 画像を並べて1枚にする。 node scripts/grid.ts 出力.jpg 列数 幅 画像… */
import { chromium } from 'playwright-core';
import { readFileSync } from 'node:fs';
const [out, cols, w, ...files] = process.argv.slice(2) as [string, string, string, ...string[]];
const b = await chromium.launch({ channel: 'chrome' }); const p = await b.newPage({ viewport: { width: +w, height: 400 } });
await p.setContent(`<body style="margin:0;background:#222;display:grid;gap:4px;align-items:start;grid-template-columns:repeat(${cols},1fr)">` + files.map((f) => `<img style="width:100%" src="data:image/${f.endsWith('png') ? 'png' : 'jpeg'};base64,${readFileSync(f).toString('base64')}">`).join(''));
await p.waitForTimeout(400); await p.screenshot({ path: out, type: 'jpeg', quality: 88, fullPage: true }); await b.close();
