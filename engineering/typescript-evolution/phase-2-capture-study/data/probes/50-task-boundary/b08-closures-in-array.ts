// B08: two closures over one variable reach the callee in one object each; both write, the caller reads.
class Op { run: (n: number) => void; constructor(run: (n: number) => void) { this.run = run; } }
async function work(a: Op, b: Op): Promise<number> { a.run(2); b.run(3); a.run(4); return 0; }
async function run(): Promise<string> {
  let v = 1;
  const add = new Op(n => { v += n; });
  const mul = new Op(n => { v *= n; });
  await work(add, mul);
  return `${v}`;
}
console.log(await run());

export {};
