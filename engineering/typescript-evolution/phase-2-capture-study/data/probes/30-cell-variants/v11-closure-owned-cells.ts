// A shared binding declared inside a closure body, and one inside a method.
class Counter {
  base = 100;
  make(): () => number {
    let n = this.base;
    return () => { n += 1; return n; };
  }
}
function run(): string {
  const outer = (): (() => number) => {
    let k = 0;
    const inner = (): number => { k += 2; return k; };
    k += 1;
    return inner;
  };
  const f = outer(); const g = outer();
  const m = new Counter().make();
  return `${f()} ${f()} ${g()} ${m()} ${m()}`;
}
console.log(run());
