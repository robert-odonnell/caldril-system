// L01: the owner's example. A binding outlives the call that declared it (no task involved).
function counter(): () => number {
  let n = 0;
  return () => ++n;
}
const next = counter();
const a = next();
const b = next();
console.log(`${a} ${b}`);

export {};
