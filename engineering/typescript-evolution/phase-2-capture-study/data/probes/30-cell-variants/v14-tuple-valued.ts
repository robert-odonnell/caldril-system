// A shared binding holding a fixed tuple and one holding an object literal.
interface P { x: number; y: number }
function run(): string {
  let pair: [number, number] = [1, 2];
  let p: P = { x: 1, y: 2 };
  const flip = (): void => { pair = [pair[1], pair[0]]; p = { x: p.y, y: p.x }; };
  flip();
  pair = [pair[0] + 10, pair[1]];
  return `${pair[0]} ${pair[1]} ${p.x} ${p.y}`;
}
console.log(run());
