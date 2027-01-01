// Manual (not tsc-clean: uses Task.get()): a shared binding of an async function written by a
// synchronous lambda across awaits. Node equivalent prints "13 abb".
async function tick(): Promise<number> { return 1; }
async function run(): Promise<string> {
  let n = 0;
  let s = "a";
  const bump = (): void => { n += 1; s += "b"; };
  bump();
  n += await tick();
  bump();
  await tick();
  n += 10;
  return `${n} ${s}`;
}
console.log(run().get());
