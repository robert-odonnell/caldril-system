// B12: the task is first awaited by another task (not the one that started it), then by its starter.
async function work(log: (n: number) => void): Promise<number> { log(5); return 1; }
async function waitFor(t: Promise<number>): Promise<number> { return await t; }
async function run(): Promise<string> {
  let total = 0;
  const t = work(n => { total += n; });
  const r = await waitFor(t);
  const before = total;
  await t;
  return `${before} ${total} ${r}`;
}
console.log(await run());

export {};
