// I02: the child assigns one object it built to two bindings of the caller; they must alias.
class Box { value: number = 0; }
async function child(a: (b: Box) => void, c: (b: Box) => void): Promise<number> {
  const box = new Box();
  a(box); c(box);
  box.value = 7;
  return 0;
}
async function run(): Promise<string> {
  let left: Box | null = null;
  let right: Box | null = null;
  await child(b => { left = b; }, b => { right = b; });
  left!.value += 1;
  return `${left === right} ${right!.value}`;
}
console.log(await run());

export {};
