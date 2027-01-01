// B02: a callback run inside an async callee assigns arrays it built (numbers and strings) to the caller's variables.
function show(xs: number[]): string { let s = ""; for (const x of xs) { s += `${x},`; } return s; }
function showAll(xs: string[]): string { let s = ""; for (const x of xs) { s += `${x},`; } return s; }
async function work(add: (n: number) => void): Promise<number> { add(1); add(2); add(3); return 3; }
async function run(): Promise<string> {
  let xs: number[] = [];
  let names: string[] = ["z"];
  await work(n => { xs = [...xs, n * 2]; names = [...names, `n${n}`]; });
  xs.push(100);
  return `${show(xs)} ${showAll(names)} ${xs.length}`;
}
console.log(await run());

export {};
