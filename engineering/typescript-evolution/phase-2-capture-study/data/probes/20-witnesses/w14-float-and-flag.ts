function each(xs: number[], f: (x: number) => void): void { for (const x of xs) f(x); }
function run(): string {
  let total = 0.5;
  let seen = false;
  let big = 0;
  each([1.25, 2.5], x => { total += x; seen = true; big += 4000000000; });
  return `${total} ${seen} ${big}`;
}
console.log(run());
