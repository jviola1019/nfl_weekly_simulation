import { readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { describe, expect, it } from "vitest";

/** The 3D replay may cost nothing until a reader opens it, so no file may import it in a way that puts it in a page. */
const SRC = resolve(import.meta.dirname, "../../..");
const HERE = import.meta.dirname;
const files = (dir: string): string[] => readdirSync(dir).flatMap((n) => (statSync(join(dir, n)).isDirectory() ? files(join(dir, n)) : /\.tsx?$/.test(n) && !n.includes(".test.") ? [join(dir, n)] : []));

function importsOf(file: string): string[] {
  const code = readFileSync(file, "utf8");
  return [...code.matchAll(/^(?:import|export)\s+(?!type\b)[^;]*?from\s+["']([^"']+)["']/gm)].map((m) => m[1]!).map((s) => (s.startsWith("@/") ? join(SRC, s.slice(2)) : s.startsWith(".") ? resolve(dirname(file), s) : s));
}

describe("the 3D replay loads on demand", () => {
  it("is imported from outside its folder only through a dynamic import", () => {
    const outside = files(SRC).filter((f) => !f.startsWith(HERE)).filter((f) => importsOf(f).some((i) => i.startsWith(HERE)));
    expect(outside.map((f) => relative(SRC, f))).toEqual([]);
    expect(readFileSync(join(SRC, "components/replay/GameReplay.tsx"), "utf8")).toContain('import("@/components/replay/stadium/StadiumField")');
  });

  it("the component itself asks for three.js and the models only when it runs", () => {
    const own = importsOf(join(HERE, "StadiumField.tsx"));
    expect(own).not.toContain(join(HERE, "stadium"));
    expect(own).not.toContain("three");
  });
});
