/** WGSL の `@bind var` 宣言から明示的な BindGroupLayout を作り、名前でリソースを渡せるようにする。 */
export type Resource = GPUBuffer | GPUTextureView | GPUSampler;

/** 32bit 浮動小数のテクスチャ。補間せず textureLoad だけで読む */
const UNFILTERABLE = new Set(['visT', 'gA', 'gAp', 'accIn', 'accT']);

interface Decl { name: string; entry: GPUBindGroupLayoutEntry }

function parse(src: string, visibility: number, fmt: Record<string, string>): { code: string; decls: Decl[] } {
  const decls: Decl[] = [];
  const code = src.replace(/@bind\s+var(<[^>]*>)?\s+(\w+)\s*:\s*([^;]+);/g, (_m, space: string | undefined, name: string, type: string) => {
    const binding = decls.length;
    for (const k in fmt) type = type.replace(k, fmt[k]!);
    let entry: GPUBindGroupLayoutEntry;
    if (space?.includes('uniform')) entry = { binding, visibility, buffer: { type: 'uniform' } };
    else if (space?.includes('read_write')) entry = { binding, visibility, buffer: { type: 'storage' } };
    else if (space?.includes('storage')) entry = { binding, visibility, buffer: { type: 'read-only-storage' } };
    else if (type.startsWith('sampler')) entry = { binding, visibility, sampler: {} };
    else {
      const dim = type.includes('_3d') ? '3d' : type.includes('2d_array') ? '2d-array' : '2d';
      const st = /texture_storage_\w+<\s*(\w+)\s*,\s*(\w+)/.exec(type);
      if (st) entry = { binding, visibility, storageTexture: { format: st[1] as GPUTextureFormat, access: st[2] === 'read' ? 'read-only' : 'write-only', viewDimension: dim } };
      else entry = { binding, visibility, texture: { sampleType: UNFILTERABLE.has(name) ? 'unfilterable-float' : 'float', viewDimension: dim } };
    }
    decls.push({ name, entry });
    return `@group(0) @binding(${binding}) var${space ?? ''} ${name}: ${type};`;
  });
  return { code, decls };
}

export class ShaderLib {
  private queue: Promise<unknown> = Promise.resolve();
  /** onStep を渡すと、1つずつ順に準備して、終わるたびに名前を知らせる。Safari は同時に頼んでも順に処理し、全部終わるまで何も返さない */
  constructor(readonly device: GPUDevice, readonly fmt: Record<string, string>, readonly onStep?: (label: string) => void) {}
  private make(d: GPUComputePipelineDescriptor): Promise<GPUComputePipeline> {
    if (!this.onStep) return this.device.createComputePipelineAsync(d);
    const r = this.queue.then(() => this.device.createComputePipelineAsync(d)).then((p) => { this.onStep!(d.label ?? ''); return p; }); this.queue = r.catch(() => {}); return r;
  }
  async compute(label: string, sources: string[], entries: string[]): Promise<Kernel> {
    const { code, decls } = parse(sources.join('\n'), GPUShaderStage.COMPUTE, this.fmt);
    const { module, layout, pipelineLayout } = await this.build(label, code, decls);
    const pipes: Record<string, GPUComputePipeline> = {};
    await Promise.all(entries.map(async (e) => {
      pipes[e] = await this.make({ label: `${label}.${e}`, layout: pipelineLayout, compute: { module, entryPoint: e } });
    }));
    return new Kernel(this.device, label, layout, decls, pipes);
  }
  async render(label: string, sources: string[], format: GPUTextureFormat): Promise<{ kernel: Kernel; pipeline: GPURenderPipeline }> {
    const { code, decls } = parse(sources.join('\n'), GPUShaderStage.FRAGMENT, this.fmt);
    const { module, layout, pipelineLayout } = await this.build(label, code, decls);
    const pipeline = await this.device.createRenderPipelineAsync({ label, layout: pipelineLayout, vertex: { module }, fragment: { module, targets: [{ format }] } });
    return { kernel: new Kernel(this.device, label, layout, decls, {}), pipeline };
  }
  private async build(label: string, code: string, decls: Decl[]) {
    const module = this.device.createShaderModule({ label, code });
    const info = await module.getCompilationInfo();
    const errs = info.messages.filter((m) => m.type === 'error');
    if (errs.length) {
      const lines = code.split('\n');
      throw new Error(`${label}: ` + errs.slice(0, 5).map((m) => `${m.message}\n  ${lines[m.lineNum - 1] ?? ''}`).join('\n'));
    }
    const layout = this.device.createBindGroupLayout({ label, entries: decls.map((d) => d.entry) });
    return { module, layout, pipelineLayout: this.device.createPipelineLayout({ bindGroupLayouts: [layout] }) };
  }
}

export class Kernel {
  constructor(
    readonly device: GPUDevice, readonly label: string, readonly layout: GPUBindGroupLayout,
    private readonly decls: Decl[], readonly pipes: Record<string, GPUComputePipeline>,
  ) {}
  bind(res: Record<string, Resource>): GPUBindGroup {
    return this.device.createBindGroup({
      label: this.label, layout: this.layout,
      entries: this.decls.map((d) => {
        const r = res[d.name];
        if (!r) throw new Error(`${this.label}: リソース ${d.name} が未指定`);
        return { binding: d.entry.binding, resource: r instanceof GPUBuffer ? { buffer: r } : r };
      }),
    });
  }
}
