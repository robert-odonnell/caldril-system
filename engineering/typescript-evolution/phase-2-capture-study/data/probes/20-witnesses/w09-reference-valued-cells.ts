function run(): string {
  let xs: number[] = [];
  let label = "a";
  let f = (): number => 1;
  const add = (n: number): void => { xs = xs.concat([n]); label += "b"; };
  const swap = (): void => { f = (): number => 2; };
  add(1); add(2);
  swap();
  return `${xs.length} ${label} ${f()}`;
}
console.log(run());
