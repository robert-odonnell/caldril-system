// E2ts: child task writes a reference it built into a parent-owned class instance.
class Box { n: number = 1; s: string = "a"; }
async function fill(b: Box, k: number): Promise<void> { b.s = b.s + `x${k}`; }
async function run(): Promise<string> {
  const b = new Box();
  await fill(b, 7);
  return b.s;
}
console.log(run().get());
