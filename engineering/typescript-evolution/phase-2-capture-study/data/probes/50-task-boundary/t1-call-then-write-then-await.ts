// T1: the task is started, the parent writes the shared variable, then awaits.
// JS runs the callee synchronously up to its first await AT THE CALL.
async function work(log: (n: number) => void): Promise<number> { log(1); log(2); return 2; }
async function run(): Promise<string> {
  let total = 0;
  const t = work(n => { total += n; });
  const seenAfterCall = total;   // JS: 3 (callee already ran). Caldril: 0 (callee not started).
  total = 100;                   // JS: 100 overwrites 3. Caldril: callee later adds to 100.
  await t;
  return `${seenAfterCall} ${total}`;
}
console.log(await run());

export {};
