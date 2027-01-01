// S06: the child appends to an array variable between awaits; the parent reads the length while it is suspended.
function show(xs: number[]): string { let s = ""; for (const x of xs) { s += `${x},`; } return s; }
async function tick(): Promise<number> { return 1; }
async function work(add: (n: number) => void): Promise<number> {
  for (let i = 0; i < 4; i++) { add(i); await tick(); }
  return 0;
}
async function run(): Promise<string> {
  let xs: number[] = [];
  const t = work(n => { xs = [...xs, n]; });
  await tick(); await tick();
  const mid = xs.length > 0;
  await t;
  return `${mid} ${show(xs)}`;
}
console.log(await run());

export {};
