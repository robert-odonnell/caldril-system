// B07: the callee both calls a closure held in an object and writes a scalar field of that object.
class Ctx { calls: number = 0; emit: (n: number) => void; constructor(emit: (n: number) => void) { this.emit = emit; } }
async function work(ctx: Ctx): Promise<number> { ctx.emit(5); ctx.calls += 1; ctx.emit(6); ctx.calls += 1; return 0; }
async function run(): Promise<string> {
  let total = 0;
  const ctx = new Ctx(n => { total += n; });
  await work(ctx);
  return `${total} ${ctx.calls}`;
}
console.log(await run());

export {};
