/** TypeScript と WGSL で構造体のずれが起きないよう、1つの定義から WGSL 宣言と書き込み関数を作る。 */
export type Field = 'f32' | 'vec4f' | 'mat4x4f' | readonly ['vec4f' | 'f32', number];

export class StructLayout<T extends Record<string, Field>> {
  readonly wgsl: string;
  readonly size: number;
  readonly offsets: Record<keyof T, number>;
  readonly name: string;
  constructor(name: string, fields: T) {
    this.name = name;
    let off = 0;
    const offsets = {} as Record<keyof T, number>;
    const lines: string[] = [];
    let pad = 0;
    const align16 = () => {
      while (off % 4) {
        lines.push(`  pad${pad++}: f32,`);
        off++;
      }
    };
    for (const key of Object.keys(fields) as (keyof T & string)[]) {
      const f = fields[key]!;
      if (f === 'f32') {
        offsets[key] = off++;
        lines.push(`  ${key}: f32,`);
      } else {
        align16();
        offsets[key] = off;
        if (f === 'vec4f') off += 4;
        else if (f === 'mat4x4f') off += 16;
        else if (f[0] === 'vec4f') off += 4 * f[1];
        else throw new Error('f32 配列は uniform で使えないため vec4f を使うこと');
        lines.push(`  ${key}: ${typeof f === 'string' ? f : `array<${f[0]}, ${f[1]}>`},`);
      }
    }
    align16();
    this.offsets = offsets;
    this.size = off * 4;
    this.wgsl = `struct ${name} {\n${lines.join('\n')}\n}\n`;
  }
  writer(count = 1) {
    const data = new Float32Array((this.size / 4) * count);
    const stride = this.size / 4;
    return {
      data,
      set: (key: keyof T, v: number | ArrayLike<number>, sub = 0, index = 0) => {
        const o = index * stride + this.offsets[key] + sub * 4;
        if (typeof v === 'number') data[o] = v;
        else data.set(v, o);
      },
    };
  }
}
