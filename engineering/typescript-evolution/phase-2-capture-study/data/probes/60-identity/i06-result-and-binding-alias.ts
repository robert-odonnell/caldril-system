// I06: the child assigns an object it built to the caller's binding and also returns it; both are one object.
class Box { value: number = 0; }
async function child(publish: (b: Box) => void): Promise<Box> {
  const box = new Box();
  publish(box);
  return box;
}
async function run(): Promise<string> {
  let held: Box | null = null;
  const r = await child(b => { held = b; });
  r.value = 4;
  return `${held === r} ${held!.value}`;
}
console.log(await run());

export {};
