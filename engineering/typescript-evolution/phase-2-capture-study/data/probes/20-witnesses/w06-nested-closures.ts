function run(): string {
  let n = 0;
  const mk = (step: number): (() => void) => () => { n += step; };
  const a = mk(1);
  const b = mk(10);
  a(); b(); a();
  const deep = (): (() => (() => number)) => () => () => n;
  return `${n} ${deep()()()}`;
}
console.log(run());
