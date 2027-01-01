// F2: the same task awaited twice.
async function work(log: (n: number) => void): Promise<number> { log(7); return 1; }
async function run(): Promise<string> {
  let total = 0;
  const t = work(n => { total += n; });
  const a = await t;
  const b = await t;
  return `${total} ${a + b}`;
}
console.log(await run());

export {};
