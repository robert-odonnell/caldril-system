// T7: the child stores the closure in a parent-owned object; the parent calls it after the child is done.
class Holder { cb: ((n: number) => void) | null = null; }
async function work(h: Holder, log: (n: number) => void): Promise<number> { h.cb = log; log(1); return 0; }
async function run(): Promise<string> {
  let total = 0;
  const h = new Holder();
  await work(h, n => { total += n; });
  h.cb!(10);
  return `${total}`;
}
console.log(await run());

export {};
