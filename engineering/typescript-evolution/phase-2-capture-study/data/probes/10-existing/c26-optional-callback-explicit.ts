// Optional callbacks tested against undefined and called with ?.().
function each(xs: number[], visit?: (x: number) => void, done?: () => string): string {
  for (const x of xs) if (visit !== undefined) visit(x);
  return done?.() ?? "no-done";
}
let seen = 0;
const r1 = each([1, 2, 3], x => { seen += x; });
const r2 = each([4], undefined, () => "done");
console.log(`${seen} ${r1} ${r2}`);
