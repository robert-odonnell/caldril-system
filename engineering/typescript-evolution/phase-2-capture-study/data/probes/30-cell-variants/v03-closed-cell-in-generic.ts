// A shared binding of closed type inside a generic function.
function count<T>(xs: T[], keep: (x: T) => boolean): number {
  let n = 0;
  xs.forEach(x => { if (keep(x)) n += 1; });
  return n;
}
console.log(`${count([1, 2, 3, 4], x => x > 1)} ${count(["a", "bb"], s => s.length > 1)}`);
