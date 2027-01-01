// F1: the child writes the shared scalar, then throws; the parent catches around the await.
async function work(log: (n: number) => void): Promise<number> { log(7); throw new Error("boom"); }
async function run(): Promise<string> {
  let total = 0;
  let caught = "no";
  try { await work(n => { total += n; }); } catch (e) { caught = "yes"; }
  return `${total} ${caught}`;
}
console.log(await run());

export {};
