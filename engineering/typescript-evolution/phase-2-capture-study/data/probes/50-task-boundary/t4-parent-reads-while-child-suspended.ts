// T4: parent reads the variable while the child is suspended at its own await.
async function tick(): Promise<number> { return 1; }
async function work(log: (n: number) => void): Promise<number> {
  log(1); await tick(); await tick(); await tick(); log(10); return 0;
}
async function run(): Promise<string> {
  let total = 0;
  const t = work(n => { total += n; });
  await tick();
  const mid = total;
  await t;
  return `${mid} ${total}`;
}
console.log(await run());

export {};
