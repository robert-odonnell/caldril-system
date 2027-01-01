function run(): string {
  let n = 0;
  const inc = (): void => { n += 1; };
  const get = (): number => n;
  inc();
  n += 10;
  inc();
  return `${n} ${get()}`;
}
console.log(run());
