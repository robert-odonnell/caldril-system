// T5: Promise.all concurrency.
async function work(tag: number, log: (n: number) => void): Promise<number> { log(tag); return tag; }
async function run(): Promise<string> {
  let total = 0;
  const cb = (n: number): void => { total += n; };
  const rs = await Promise.all([work(1, cb), work(2, cb)]);
  return `${total} ${rs.length}`;
}
console.log(await run());

export {};
