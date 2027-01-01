// L04: the child publishes a closure that writes its own binding, and finishes; the caller then calls it.
class Bumper {
  bump: () => number;
  constructor(bump: () => number) { this.bump = bump; }
}
async function child(publish: (b: Bumper) => void): Promise<number> {
  let n = 10;
  publish(new Bumper(() => { n += 1; return n; }));
  return 0;
}
async function run(): Promise<string> {
  let bumper: Bumper | null = null;
  await child(b => { bumper = b; });
  const a = bumper!.bump();
  const b = bumper!.bump();
  return `${a} ${b}`;
}
console.log(await run());

export {};
