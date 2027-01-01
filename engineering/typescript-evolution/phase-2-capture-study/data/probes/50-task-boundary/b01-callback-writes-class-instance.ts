// B01: a callback run inside an async callee assigns a class instance it built to the caller's variable.
class Point { x: number; y: number; constructor(x: number, y: number) { this.x = x; this.y = y; } }
async function work(set: (x: number, y: number) => void): Promise<number> { set(3, 4); return 1; }
async function run(): Promise<string> {
  let p = new Point(0, 0);
  const first = p;
  await work((x, y) => { p = new Point(x, y); });
  p.x += 10;
  return `${p.x} ${p.y} ${first.x} ${p === first}`;
}
console.log(await run());

export {};
