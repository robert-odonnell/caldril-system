// I05: an object the caller owns, passed into an async callee and returned, is the same object.
class Box { value: number = 0; }
async function same(b: Box): Promise<Box> { return b; }
async function run(): Promise<string> {
  const x = new Box();
  const y = await same(x);
  y.value = 3;
  return `${x === y} ${x.value}`;
}
console.log(await run());

export {};
