// B03: a callback run inside an async callee assigns a closure it built; that closure writes another shared variable.
async function work(install: (step: number) => void): Promise<number> { install(5); return 0; }
async function run(): Promise<string> {
  let total = 1;
  let bump: () => void = () => { total += 1; };
  await work(step => { bump = () => { total += step; }; });
  bump();
  bump();
  return `${total}`;
}
console.log(await run());

export {};
