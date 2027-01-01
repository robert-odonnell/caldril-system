// I01: the owner's example. The child builds an object, assigns it to the caller's binding, then mutates it.
class Box { value: number = 0; }
async function child(publish: (b: Box) => void): Promise<number> {
  const box = new Box();
  publish(box);
  box.value = 42;
  return 0;
}
async function run(): Promise<string> {
  let captured: Box | null = null;
  await child(b => { captured = b; });
  return `${captured!.value}`;
}
console.log(await run());

export {};
