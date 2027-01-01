function run(): string {
  const base = 7;
  let once = 3;
  const f = (x: number): number => x + base + once;
  return `${f(1)} ${f(2)}`;
}
console.log(run());
