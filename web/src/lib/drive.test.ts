import { describe, expect, it } from "vitest";
import { type Drive, downAndDistance, drivePosition, driveState } from "./drive";

const yards: [string, string] = ["yard", "yards"];
const over = (d: Partial<Drive> = {}): Drive => ({ target: 240, side: "over", current: 0, down: 1, final: false, unit: yards, ...d });
const under = (d: Partial<Drive> = {}): Drive => over({ target: 4, side: "under", unit: ["catch", "catches"], ...d });

describe("driveState", () => {
  it("an over is reached as soon as it gets to its number, and falls short only at the end", () => {
    expect(driveState(over({ current: 118 }))).toBe("running");
    expect(driveState(over({ current: 240 }))).toBe("reached");
    expect(driveState(over({ current: 239, final: true }))).toBe("short");
  });
  it("an under is broken as soon as its number is reached, and held only at the end", () => {
    expect(driveState(under({ current: 3 }))).toBe("running");
    expect(driveState(under({ current: 4 }))).toBe("broken");
    expect(driveState(under({ current: 3, final: true }))).toBe("held");
  });
  it("yards can be lost again, so a yardage over is only past its number until the end", () => {
    expect(driveState(over({ current: 246, canFall: true }))).toBe("past");
    expect(driveState(over({ current: 246, canFall: true, final: true }))).toBe("reached");
    expect(driveState(under({ current: 5, canFall: true }))).toBe("past");
    expect(downAndDistance(over({ current: 246, down: 3, canFall: true }))).toBe("3rd, 6 yards past it");
  });
  it("has no state without a number, so a page never guesses one", () => {
    expect(driveState(over({ current: null }))).toBe("unknown");
  });
});

describe("downAndDistance", () => {
  it("reads as a down and what is left to go", () => {
    expect(downAndDistance(over())).toBe("1st and 240");
    expect(downAndDistance(over({ current: 122, down: 3 }))).toBe("3rd and 118");
  });
  it("an under counts what is left to give", () => {
    expect(downAndDistance(under())).toBe("1st, 3 catches to give");
    expect(downAndDistance(under({ current: 2, down: 3 }))).toBe("3rd, 1 catch to give");
    expect(downAndDistance(under({ current: 3, down: 4 }))).toBe("4th, 0 catches to give");
  });
  it("says how it ended", () => {
    expect(downAndDistance(over({ current: 251 }))).toBe("Reached, 251");
    expect(downAndDistance(over({ current: 235, final: true }))).toBe("Stopped 5 short");
    expect(downAndDistance(under({ current: 6 }))).toBe("Broken at 6");
    expect(downAndDistance(under({ current: 2, final: true }))).toBe("Held to 2");
    expect(downAndDistance(over({ current: null }))).toBe("No number yet");
  });
});

describe("drivePosition", () => {
  it("is the share of the way to the number, kept on the field", () => {
    expect(drivePosition(60, 240)).toBe(25);
    expect(drivePosition(-3, 240)).toBe(0);
    expect(drivePosition(400, 240)).toBe(100);
  });
  it("rejects a target that is not a positive number", () => {
    expect(() => drivePosition(1, 0)).toThrow("drivePosition: target must be above 0");
  });
});
