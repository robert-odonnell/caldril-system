// Compile with caldril-compile compile examples/familytree.ts.

interface Person {
  readonly name: string;
  readonly born: number;
  // Where this person's parent sits in the array, or -1 for the root.
  readonly parent: number;
}

function household(): Person[] {
  const byron: Person = { name: "George Gordon Byron", born: 1788, parent: -1 };
  const ada: Person = { name: "Ada Lovelace", born: 1815, parent: 0 };
  const byronKing: Person = { name: "Byron King-Noel", born: 1836, parent: 1 };
  const anne: Person = { name: "Anne Blunt", born: 1837, parent: 1 };
  const ralph: Person = { name: "Ralph King-Milbanke", born: 1839, parent: 1 };
  const judith: Person = { name: "Judith Blunt-Lytton", born: 1873, parent: 3 };
  return [byron, ada, byronKing, anne, ralph, judith];
}

// How deep a person sits, by walking to the root. A tree this small needs
// nothing cleverer, and counting the walk is what proves the parent links are
// real rather than decorative.
function depthOf(people: Person[], person: Person): number {
  let depth = 0;
  let current = person;
  while (current.parent >= 0) {
    const parent = people.at(current.parent);
    if (parent === undefined) {
      throw new Error("Missing parent for " + current.name);
    }
    current = parent;
    depth = depth + 1;
  }
  return depth;
}

function indent(depth: number): string {
  let prefix = "";
  for (let i = 0; i < depth; i++) prefix += "  ";
  return prefix;
}

function main(): void {
  const people = household();
  const first = people.at(0);
  if (first === undefined) return;

  console.log("Byron-Lovelace, as TypeScript sees it");
  console.log("");

  let i = 0;
  let oldest = first.born;
  let deepest = 0;
  while (i < people.length) {
    const person = people[i];
    const depth = depthOf(people, person);
    console.log(indent(depth) + person.name + "  b." + person.born);
    if (person.born < oldest) {
      oldest = person.born;
    }
    if (depth > deepest) {
      deepest = depth;
    }
    i += 1;
  }

  console.log("");
  console.log("people: " + people.length);
  console.log("generations: " + (deepest + 1));
  console.log("earliest birth: " + oldest);
}

main();
