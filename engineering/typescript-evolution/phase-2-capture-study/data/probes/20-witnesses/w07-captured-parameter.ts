function run(p: number): string {
  const inc = (): void => { p += 1; };
  const get = (): number => p;
  inc(); inc();
  return `${p} ${get()}`;
}
console.log(run(40));
