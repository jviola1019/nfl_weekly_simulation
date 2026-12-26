import { describe, expect, it } from "vitest";
import { liveChance, parseSummary } from "./playSummary";

const live = [{ left: 3600, a: 0.4, b: 0, c: 0 }, { left: 1800, a: 0.2, b: 0.1, c: 0.05 }, { left: 60, a: 0, b: 0.9, c: 0.6 }];
const logit = (p: number) => Math.log(p / (1 - p));

describe("chances from any score and time", () => {
  it("uses a stored moment's own curve", () => {
    expect(logit(liveChance(live, 1800, 7, "home"))).toBeCloseTo(0.2 + 0.7 + 0.05, 10);
    expect(logit(liveChance(live, 1800, 7, "away"))).toBeCloseTo(0.2 + 0.7 - 0.05, 10);
  });
  it("interpolates the log-odds between two moments, whatever their order", () => {
    const mid = logit(liveChance([...live].reverse(), 2700, 3, "home"));
    expect(mid).toBeCloseTo((0.4 + (0.2 + 0.3 + 0.05)) / 2, 10);
  });
  it("rises with the lead and lets the score decide at 0:00", () => {
    const leads = [-14, -3, 0, 3, 14].map((m) => liveChance(live, 60, m, "home"));
    expect([...leads].sort((a, b) => a - b)).toEqual(leads);
    expect(liveChance(live, 0, 1, "away")).toBe(1);
    expect(liveChance(live, 0, 0, "away")).toBe(0.5);
    expect(liveChance(live, 0, -1, "home")).toBe(0);
  });
  it("makes a lead safer in the final seconds, with no jump at the last stored moment", () => {
    expect(liveChance(live, 59.999, 3, "home")).toBeCloseTo(liveChance(live, 60, 3, "home"), 3);
    expect(logit(liveChance(live, 15, 3, "home"))).toBeCloseTo(2 * logit(liveChance(live, 60, 3, "home")), 10);
  });
});

describe("a stored summary", () => {
  it("is refused whole when a part is missing or out of range", () => {
    expect(parseSummary({})).toBeNull();
    expect(parseSummary(null)).toBeNull();
  });
});
