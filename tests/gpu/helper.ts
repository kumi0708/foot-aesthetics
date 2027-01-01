import { launch } from '../../scripts/browser.ts';
export interface Diag { jointError: number; penetration: number; speed: number; loadKg: number; pressure: number[]; shoeError: number; shoeState: number; shoeViolation: number; calcaneusY: number }
export interface Sim { max: { jointError: number; penetration: number; speed: number; shoeError: number; shoeViolation: number }; last: Diag[]; finite: boolean; bad: string[]; data: Record<string, number[]>; don: number[]; misfit: boolean[] }
export async function open(size = 256) {
  const b = await launch({ width: size, height: size });
  return {
    ...b,
    sim: (o: { params?: object; seconds: number; settle?: number; don?: number; read?: string[] }) => b.page.evaluate(async (x) => (globalThis as any).__fa.simulate(x), o) as Promise<Sim>,
    /** 描いた画像を 64×64 に縮めた輝度と、異常画素の数で返す */
    shot: (o: object) => b.page.evaluate(async (x) => {
      const url = await (globalThis as any).__fa.capture(x); const im = new Image(); im.src = url; await im.decode();
      const c = new OffscreenCanvas(64, 64).getContext('2d')!; c.drawImage(im, 0, 0, 64, 64); const p = c.getImageData(0, 0, 64, 64).data;
      return Array.from({ length: 4096 }, (_, i) => (p[i * 4]! * 0.3 + p[i * 4 + 1]! * 0.59 + p[i * 4 + 2]! * 0.11));
    }, o) as Promise<number[]>,
    /** 描いた画像を 64×64 に縮め、赤と緑の比で返す。明るさや影に左右されずに血色だけを見る */
    blush: (o: object) => b.page.evaluate(async (x) => {
      const url = await (globalThis as any).__fa.capture(x); const im = new Image(); im.src = url; await im.decode();
      const c = new OffscreenCanvas(64, 64).getContext('2d')!; c.imageSmoothingQuality = 'high'; c.drawImage(im, 0, 0, 64, 64); const p = c.getImageData(0, 0, 64, 64).data;
      return Array.from({ length: 4096 }, (_, i) => p[i * 4]! / Math.max(p[i * 4 + 1]!, 1));
    }, o) as Promise<number[]>,
    /** 描いた画像を縮めずに返す。[r, g, b] を行の順に並べる */
    pixels: (o: object) => b.page.evaluate(async (x) => {
      const url = await (globalThis as any).__fa.capture(x); const im = new Image(); im.src = url; await im.decode();
      const c = new OffscreenCanvas(im.width, im.height).getContext('2d')!; c.drawImage(im, 0, 0); const p = c.getImageData(0, 0, im.width, im.height).data;
      return Array.from({ length: p.length / 4 }, (_, i) => [p[i * 4]!, p[i * 4 + 1]!, p[i * 4 + 2]!]);
    }, o) as Promise<number[][]>,
    /** すねと甲(画面の上 2/3)にある赤茶色の画素の割合。皮膚が靴に誤って押し込まれると、影の中の透過光だけが残ってこの色になる */
    red: (o: object) => b.page.evaluate(async (x) => {
      const url = await (globalThis as any).__fa.capture(x); const im = new Image(); im.src = url; await im.decode();
      const c = new OffscreenCanvas(im.width, im.height).getContext('2d')!; c.drawImage(im, 0, 0); const p = c.getImageData(0, 0, im.width, im.height).data; let n = 0;
      // 革と肌の境目は1画素幅の線として同じ色になる。上下左右も赤い画素だけを、斑点として数える
      const hit = (i: number) => p[i]! > 70 && p[i]! > p[i + 1]! * 2, w = im.width * 4;
      for (let i = w; i < p.length * 0.66; i += 4) if (hit(i) && hit(i - 4) && hit(i + 4) && hit(i - w) && hit(i + w)) n++;
      return n / (p.length / 4);
    }, o) as Promise<number>,
  };
}
export const pair = <T>(x: T) => [x, x];
