// L05: the declaring function returns a reader before the task that writes its binding has run;
// the caller reads after the task has finished.
class Reader {
  get: () => number;
  constructor(get: () => number) { this.get = get; }
}
async function tick(): Promise<number> { return 1; }
async function work(add: (n: number) => void): Promise<number> { await tick(); add(5); return 0; }
async function start(): Promise<Reader> {
  let total = 1;
  const t = work(n => { total += n; });
  return new Reader(() => total);
}
async function run(): Promise<string> {
  const r = await start();
  await tick(); await tick(); await tick(); await tick();
  return `${r.get()}`;
}
console.log(await run());

export {};
