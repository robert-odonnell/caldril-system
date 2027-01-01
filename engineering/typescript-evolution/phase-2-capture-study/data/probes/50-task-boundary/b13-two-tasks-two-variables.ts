// B13: two tasks started together, each writing its own variable and reading the other's; both awaited.
async function tick(): Promise<number> { return 1; }
async function work(k: number, put: (n: number) => void, peek: () => number): Promise<number> {
  put(k); await tick(); await tick(); return peek();
}
async function run(): Promise<string> {
  let a = 0;
  let b = 0;
  const ta = work(1, n => { a = n; }, () => b);
  const tb = work(2, n => { b = n; }, () => a);
  const ra = await ta;
  const rb = await tb;
  return `${a} ${b} ${ra} ${rb}`;
}
console.log(await run());

export {};
