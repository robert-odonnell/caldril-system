// Destructured let bindings shared with closures.
function run(): string {
  let [a, b] = [1, 2];
  let { p, q } = { p: "x", q: "y" };
  const swap = (): void => { const t = a; a = b; b = t; p += q; };
  swap();
  a += 10;
  return `${a} ${b} ${p} ${q}`;
}
console.log(run());
