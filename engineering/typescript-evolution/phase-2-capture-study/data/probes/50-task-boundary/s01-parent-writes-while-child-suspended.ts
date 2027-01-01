// S01: the child writes, suspends at its own await, and writes again; the parent writes in between.
async function tick(): Promise<number> { return 1; }
async function work(log: (n: number) => void): Promise<number> {
  log(1); await tick(); await tick(); await tick(); log(10); return 0;
}
async function run(): Promise<string> {
  let total = 0;
  const t = work(n => { total += n; });
  await tick();
  const mid = total;
  total += 1000;
  await t;
  return `${mid} ${total}`;
}
console.log(await run());

export {};
