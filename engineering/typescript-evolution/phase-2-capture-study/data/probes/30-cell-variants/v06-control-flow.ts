// Shared bindings declared in switch sections, try/catch/finally and nested loops.
interface Thunk { run: () => number }
function run(k: number): string {
  let out = "";
  const emit = (s: string): void => { out += s; };
  switch (k) {
    case 1: {
      let a = 1;
      const f = (): void => { a += 10; };
      f(); a += 1;
      emit(`${a}`);
      break;
    }
    default: {
      let b = "d";
      const g = (): void => { b += "!"; };
      g(); g();
      emit(b);
    }
  }
  let depth = 0;
  try {
    const enter = (): void => { depth += 1; };
    enter();
    try { enter(); throw new Error("x"); }
    finally { depth += 100; }
  } catch (e) {
    depth += 1000;
  } finally {
    emit(` ${depth}`);
  }
  const fs: Thunk[] = [];
  let w = 0;
  while (w < 3) {
    let local = w * 10;
    fs.push({ run: () => { local += 1; return local; } });
    w += 1;
  }
  for (const f of fs) emit(` ${f.run()}${f.run()}`);
  for (let i = 0; i < 3; i++) {
    for (let j = 0; j < 3; j++) {
      if (j === 1) { i += 0; continue; }
      if (j === 2 && i === 1) break;
      let t = i;
      const h = (): void => { t += j; };
      h();
      emit(` ${t}`);
    }
  }
  return out;
}
console.log(`${run(1)} | ${run(2)}`);
