import { describe, expect, it } from "vitest";
import { bestFits, fitBet, paintedShare, type ScoreBet, type ScoreGrid } from "./scoreFit";

/** Four equally likely finals: away-home 0-0, 1-0, 0-1 and 1-1. */
const grid: ScoreGrid = { size: 2, p: [0.25, 0.25, 0.25, 0.25] };
const cell = (away: number, home: number) => home * 2 + away;
const paint = (...cells: number[]) => {
  const m = new Uint8Array(4);
  for (const c of cells) m[c] = 1;
  return m;
};
const homeWins: ScoreBet = { id: "home", covers: (a, h) => h > a };
const any: ScoreBet = { id: "any", covers: () => true };
const over: ScoreBet = { id: "over", covers: (a, h) => a + h >= 1 };

describe("score fit", () => {
  it("adds up the chance of the painted scores", () => {
    expect(paintedShare(grid, paint(cell(0, 1), cell(1, 1)))).toBeCloseTo(0.5);
  });
  it("measures the match as overlap over union, with both kinds of miss", () => {
    const f = fitBet(grid, paint(cell(0, 1), cell(1, 1)), over);
    expect(f.win).toBeCloseTo(0.75);
    expect(f.match).toBeCloseTo(0.5 / 0.75);
    expect(f.missed).toBeCloseTo(0);
    expect(f.outside).toBeCloseTo(1 / 3);
  });
  it("puts an exact match first", () => {
    const out = bestFits(grid, paint(cell(0, 1)), [any, over, homeWins]);
    expect(out[0]!.bet.id).toBe("home");
    expect(out[0]!.match).toBeCloseTo(1);
  });
  it("lists a bet that pays on the same scores only once", () => {
    const twin: ScoreBet = { id: "twin", covers: (a, h) => h - a >= 1 };
    expect(bestFits(grid, paint(cell(0, 1)), [homeWins, twin]).map((f) => f.bet.id)).toEqual(["home"]);
  });
  it("returns nothing for an empty painting, never a guess", () => {
    expect(bestFits(grid, paint(), [any])).toEqual([]);
  });
  it("rejects a grid whose shares do not fit its size or do not add to 1", () => {
    expect(() => paintedShare({ size: 3, p: [1] }, new Uint8Array(9))).toThrow("score grid: expected 9 cells, got 1");
    expect(() => paintedShare({ size: 2, p: [0.5, 0, 0, 0] }, paint())).toThrow("score grid: shares add to 0.500");
  });
});
