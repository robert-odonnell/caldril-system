// Boolean, nullable number, increments and compound assignment through a cell.
function run(): string {
  let flag = false;
  let maybe: number | null = null;
  let i = 0;
  let s = "";
  const step = (): number => { flag = !flag; maybe = (maybe ?? 0.5) * 2; s += `${i}`; return i++; };
  const a = step();
  const b = step();
  i += 5;
  const c = ++i;
  const d = i--;
  step();
  return `${flag} ${maybe ?? -1} ${i} ${s} ${a}${b}${c}${d}`;
}
console.log(run());
