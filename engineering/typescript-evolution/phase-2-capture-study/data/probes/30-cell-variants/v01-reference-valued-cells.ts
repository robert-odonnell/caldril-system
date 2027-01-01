// w09 without Array.concat: array-, string- and function-valued shared bindings.
function run(): string {
  let xs: number[] = [];
  let label = "a";
  let f = (): number => 1;
  const add = (n: number): void => { xs = [...xs, n]; label += "b"; };
  const swap = (): void => { f = (): number => 2; };
  add(1); add(2);
  swap();
  return `${xs.length} ${label} ${f()}`;
}
console.log(run());
