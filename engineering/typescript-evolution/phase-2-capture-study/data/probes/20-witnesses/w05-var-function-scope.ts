function run(): string {
  var v = 1;
  const read = (): number => v;
  const write = (): void => { v = v * 3; };
  v = 2;
  write();
  return `${v} ${read()}`;
}
console.log(run());
