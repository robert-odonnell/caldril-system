// B09: the callee returns a value built from the callback's writes; the caller combines result and variable.
function show(xs: number[]): string { let s = ""; for (const x of xs) { s += `${x},`; } return s; }
async function work(next: () => number): Promise<number[]> { return [next(), next(), next()]; }
async function run(): Promise<string> {
  let seq = 10;
  const got = await work(() => { seq += 1; return seq; });
  return `${show(got)} ${seq}`;
}
console.log(await run());

export {};
