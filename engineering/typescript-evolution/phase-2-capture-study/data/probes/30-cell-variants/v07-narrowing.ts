// Narrowing of a shared binding of union and nullable type.
function run(): string {
  let v: number | null = null;
  let u: string | number = "s";
  const setV = (): void => { v = 3; };
  const setU = (): void => { u = 7; };
  let out = v === null ? "null" : "set";
  setV();
  out += ` ${(v ?? 0) + 1}`;
  const x = u;
  if (typeof x === "string") out += ` ${x.length}`;
  setU();
  const y = u;
  if (typeof y === "number") out += ` ${y + 1}`;
  return out;
}
console.log(run());
