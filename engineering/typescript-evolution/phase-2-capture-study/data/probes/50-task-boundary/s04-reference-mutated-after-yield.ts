// S04: the child assigns an object it built, suspends, then mutates that object in place and suspends again.
class Box { n: number = 0; }
async function tick(): Promise<number> { return 1; }
async function work(make: () => void, bump: () => void): Promise<number> {
  make(); await tick(); await tick(); bump(); await tick(); await tick(); bump(); return 0;
}
async function run(): Promise<string> {
  let box = new Box();
  const first = box;
  const t = work(() => { box = new Box(); box.n = 1; }, () => { box.n += 1; });
  await tick(); await tick();
  const mid = box.n;
  const midSame = box === first;
  await t;
  return `${mid} ${midSame} ${box.n} ${first.n}`;
}
console.log(await run());

export {};
