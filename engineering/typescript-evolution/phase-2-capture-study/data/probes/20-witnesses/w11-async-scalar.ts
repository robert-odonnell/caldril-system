async function run(): Promise<number> {
  let n = 0;
  const inc = async (): Promise<void> => { n += 1; };
  await inc();
  await inc();
  n += 10;
  return n;
}
run().then(v => console.log(`${v}`));
