// I04: the child keeps its own alias to an object it assigned to the caller's binding; the caller mutates it
// while the child is suspended, and the child reads it afterwards.
class Box { value: number = 0; }
class Slot { box: Box | null = null; }
async function tick(): Promise<number> { return 1; }
async function child(publish: (b: Box) => void): Promise<number> {
  const box = new Box();
  publish(box);
  await tick(); await tick(); await tick();
  return box.value;
}
async function run(): Promise<string> {
  let shared = new Slot();
  const t = child(b => { const s = new Slot(); s.box = b; shared = s; });
  await tick();
  const b = shared.box;
  if (b !== null) b.value = 9;
  const seen = await t;
  return `${seen}`;
}
console.log(await run());

export {};
