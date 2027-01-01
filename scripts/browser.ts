import { chromium, type Page } from 'playwright-core';
import { createServer } from 'vite';

/** 検証用に Vite サーバーと、普段使いのプロファイルとは別のヘッドレス Chrome を起動する。 */
export async function launch(o: { width: number; height: number; query?: string; path?: string }): Promise<{ page: Page; close: () => Promise<void>; logs: string[] }> {
  const server = await createServer({ logLevel: 'error', server: { port: 0, host: '127.0.0.1', hmr: false, forwardConsole: false }, optimizeDeps: { include: ['three', 'three/addons/controls/OrbitControls.js'] } });
  await server.listen();
  const port = (server.httpServer!.address() as { port: number }).port;
  const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--enable-unsafe-webgpu', '--use-angle=metal', '--disable-gpu-watchdog'] });
  const page = await browser.newPage({ viewport: { width: o.width, height: o.height }, deviceScaleFactor: 1 });
  const logs: string[] = [];
  page.on('console', (m) => { if (['error', 'warning'].includes(m.type()) && logs.length < 8 && !m.text().includes('404')) logs.push(`[${m.type()}] ${m.text()}`.slice(0, 1800)); });
  page.on('pageerror', (e) => logs.push(`[pageerror] ${e.message}`.slice(0, 1800)));
  const close = async () => { await browser.close(); await server.close(); };
  try {
    await page.goto(`http://127.0.0.1:${port}/${o.path ?? "dev.html"}?headless=1&${o.query ?? ''}`);
    await page.waitForFunction(() => (globalThis as any).__fa?.ready || (globalThis as any).__app?.ready || (globalThis as any).__faError, undefined, { timeout: 45000 });
    const err = await page.evaluate(() => (globalThis as any).__faError);
    if (err) throw new Error(String(err));
  } catch (e) {
    logs.forEach((l) => console.error(l));
    await close();
    throw e;
  }
  return { page, close, logs };
}
