/** GPU 時間の実測。 node scripts/perf.ts 幅 高さ '[{"name","params","scale","still"}]' */
import { launch } from './browser.ts';
setTimeout(() => process.exit(1), 60000).unref();
const [w = '1920', h = '1080', json = '[{}]'] = process.argv.slice(2);
const { page, close, logs } = await launch({ width: Number(w), height: Number(h), query: process.env.Q ?? '' });
for (const c of JSON.parse(json) as { name?: string }[]) {
  const r = await page.evaluate(async (p) => (globalThis as any).__fa.perf(p), c as any);
  const f = (x: number) => x.toFixed(1);
  console.log(`${c.name ?? ''} ${r.res.join('x')} wall ${f(r.wall)} gpu ${f(r.total)} | ` + Object.entries(r.passes as Record<string, number>).filter(([, v]) => v > 0.25).map(([k, v]) => `${k} ${f(v)}`).join(', '));
}
logs.forEach((l) => console.log(l));
await close();
