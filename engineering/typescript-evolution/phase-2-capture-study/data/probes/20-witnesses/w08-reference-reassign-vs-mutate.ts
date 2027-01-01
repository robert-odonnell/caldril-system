class P { v: number; constructor(v: number) { this.v = v; } }
function run(): string {
  let o = new P(1);
  const keep = o;
  const replace = (): void => { o = new P(50); };
  const mutate = (): void => { o.v += 1; };
  mutate();
  replace();
  mutate();
  return `${keep.v} ${o.v} ${keep === o}`;
}
console.log(run());
