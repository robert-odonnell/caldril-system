// T2: two started tasks write the same variable; both awaited afterwards.
async function tick(): Promise<number> { return 1; }
async function work(tag: number, log: (n: number) => void): Promise<number> {
  log(tag); await tick(); log(tag * 10); return 0;
}
async function run(): Promise<string> {
  let trace = 0;
  const cb = (n: number): void => { trace = trace * 1000 + n; };
  const a = work(1, cb);
  const b = work(2, cb);
  await a; await b;
  return `${trace}`;
}
console.log(await run());

export {};
