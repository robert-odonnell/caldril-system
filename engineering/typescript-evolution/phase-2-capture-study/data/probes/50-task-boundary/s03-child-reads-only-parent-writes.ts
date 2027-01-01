// S03: the child only reads the variable (after suspending); the parent writes it while the child is suspended.
async function tick(): Promise<number> { return 1; }
async function work(read: () => number): Promise<number> {
  const a = read(); await tick(); await tick(); await tick(); const b = read(); return a * 100 + b;
}
async function run(): Promise<string> {
  let v = 1;
  const t = work(() => v);
  await tick();
  v = 7;
  const r = await t;
  return `${r} ${v}`;
}
console.log(await run());

export {};
