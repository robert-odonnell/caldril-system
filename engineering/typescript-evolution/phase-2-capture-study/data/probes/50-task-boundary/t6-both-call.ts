// T6: the parent invokes the closure while a started child also holds it.
async function tick(): Promise<number> { return 1; }
async function work(log: (n: number) => void): Promise<number> { log(1); await tick(); log(1); return 0; }
async function run(): Promise<string> {
  let total = 0;
  const cb = (n: number): void => { total += n; };
  const t = work(cb);
  cb(100);
  const mid = total;
  await t;
  cb(1000);
  return `${mid} ${total}`;
}
console.log(await run());

export {};
