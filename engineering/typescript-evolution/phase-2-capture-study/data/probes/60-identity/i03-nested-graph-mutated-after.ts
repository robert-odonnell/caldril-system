// I03: the child assigns a graph it built (an object holding an array of objects), then mutates inside it.
class Leaf { n: number = 0; }
class Tree { leaves: Leaf[] = []; }
async function child(publish: (t: Tree) => void): Promise<number> {
  const tree = new Tree();
  const first = new Leaf();
  tree.leaves.push(first);
  publish(tree);
  first.n = 5;
  tree.leaves.push(new Leaf());
  return 0;
}
async function run(): Promise<string> {
  let held: Tree | null = null;
  await child(t => { held = t; });
  return `${held!.leaves.length} ${held!.leaves[0].n}`;
}
console.log(await run());

export {};
