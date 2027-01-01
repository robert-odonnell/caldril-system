function run(): string {
  let sum = 0;
  const fs: (() => void)[] = [];
  for (const k of [1, 2, 3]) fs.push(() => { sum += k; });
  for (const f of fs) f();
  for (const f of fs) f();
  return `${sum}`;
}
console.log(run());
