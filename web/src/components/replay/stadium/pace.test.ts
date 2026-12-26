import { describe, expect, it } from "vitest";
import { createPace, PACE_FRAMES } from "./pace";

const run = (pace: ReturnType<typeof createPace>, ms: number, frames: number) => Array.from({ length: frames }, () => pace(ms)).filter((x) => x !== null);

describe("how the 3D view keeps up on a slow phone", () => {
  it("leaves a phone that keeps up alone", () => {
    expect(run(createPace(), 16.7, 600)).toEqual([]);
  });

  it("lowers the detail one step at a time while frames stay slow, and stops at the lowest", () => {
    const pace = createPace();
    expect(run(pace, 45, PACE_FRAMES - 1)).toEqual([]);
    expect(pace(45)).toBe(1);
    expect(run(pace, 45, PACE_FRAMES)).toEqual([2]);
    expect(run(pace, 45, 600)).toEqual([]);
  });

  it("stops after one step when that was enough", () => {
    const pace = createPace();
    expect(run(pace, 40, PACE_FRAMES)).toEqual([1]);
    expect(run(pace, 18, 600)).toEqual([]);
  });

  it("does not count a pause, such as another tab, as a slow frame", () => {
    const pace = createPace();
    expect(run(pace, 900, 300)).toEqual([]);
    expect(run(pace, 16, PACE_FRAMES)).toEqual([]);
  });
});
