// A closure created before the declaration of the binding it shares (legal: called after).
function run(): number {
  const get = (): number => x;
  let x = 1;
  x = 2;
  return get();
}
console.log(`${run()}`);
