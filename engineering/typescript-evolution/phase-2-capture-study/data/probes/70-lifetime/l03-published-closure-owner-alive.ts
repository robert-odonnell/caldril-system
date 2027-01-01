// L03: the child publishes a closure over its own binding, then keeps writing the binding while the caller
// reads through the closure. One location must be seen by both.
class Reader {
  get: () => number;
  constructor(get: () => number) { this.get = get; }
}
async function tick(): Promise<number> { return 1; }
async function child(publish: (r: Reader) => void): Promise<number> {
  let n = 1;
  publish(new Reader(() => n));
  await tick();
  n = 2;
  await tick(); await tick();
  n = 3;
  return 0;
}
async function run(): Promise<string> {
  let reader: Reader | null = null;
  const t = child(r => { reader = r; });
  await tick(); await tick();
  const mid = reader!.get();
  await t;
  return `${mid} ${reader!.get()}`;
}
console.log(await run());

export {};
