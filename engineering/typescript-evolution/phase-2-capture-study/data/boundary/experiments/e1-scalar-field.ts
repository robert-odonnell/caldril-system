// E1ts: child task writes a scalar field of a parent-owned class instance.
class Box { n: number = 1; s: string = "a"; }
async function bump(b: Box): Promise<void> { b.n = b.n + 41; }
async function run(): Promise<string> {
  const b = new Box();
  await bump(b);
  return `${b.n}`;
}
console.log(run().get());
