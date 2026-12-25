import { describe, expect, it } from "vitest";
import { boxScore, neighbours, shareOver, sortSamples, statOf, type SamplePlayer, type SimSample } from "./simSamples";

const s = (simNo: number, home: number, away: number, stats: SimSample["stats"] = {}): SimSample => ({ simNo, homeScore: home, awayScore: away, stats });
const SAMPLES = [
  s(1, 20, 17, { p1: { receiving_yards: 40, receptions: 3 }, p2: { receiving_yards: 0 } }),
  s(2, 10, 24, { p1: { receiving_yards: 12, receptions: 1 }, p2: { receiving_yards: 55 } }),
  s(3, 31, 28, { p1: { receiving_yards: 77, receptions: 6 }, p2: { receiving_yards: 31 } }),
  s(4, 13, 13, { p1: { receiving_yards: 40, receptions: 2 }, p2: { receiving_yards: 20 } })
];

describe("what a sample is sorted by", () => {
  it("is the home margin, the total, or a player's number", () => {
    expect(statOf(SAMPLES[1]!, { kind: "margin" })).toBe(-14);
    expect(statOf(SAMPLES[1]!, { kind: "total" })).toBe(34);
    expect(statOf(SAMPLES[2]!, { kind: "player", playerId: "p1", marketId: "receiving_yards" })).toBe(77);
  });
  it("is null when the run has no such number, never 0", () => {
    expect(statOf(SAMPLES[0]!, { kind: "player", playerId: "nobody", marketId: "receptions" })).toBeNull();
  });
});

describe("the wall", () => {
  const by = { kind: "player", playerId: "p1", marketId: "receiving_yards" } as const;
  it("runs from the highest to the lowest, ties in simulation order", () => {
    expect(sortSamples(SAMPLES, by).map((x) => x.simNo)).toEqual([3, 1, 4, 2]);
  });
  it("its share over a line counts only samples above it; a push is on neither side", () => {
    expect(shareOver(SAMPLES, by, 39.5)).toEqual({ over: 0.75, under: 0.25, n: 4 });
    expect(shareOver(SAMPLES, by, 40)).toEqual({ over: 0.25, under: 0.25, n: 4 });
  });
  it("steps to the next sample along the wall and stops at its ends", () => {
    const order = sortSamples(SAMPLES, by);
    expect(neighbours(order, 1)).toEqual({ previous: 3, next: 4, index: 1 });
    expect(neighbours(order, 3)).toEqual({ previous: null, next: 1, index: 0 });
    expect(neighbours(order, 99)).toBeNull();
  });
});

describe("the box score of one simulated game", () => {
  const players: SamplePlayer[] = [
    { playerId: "p1", fullName: "A One", teamId: "SEA", lines: { receiving_yards: 39.5, receptions: 2.5 } },
    { playerId: "p2", fullName: "B Two", teamId: "LA", lines: { receiving_yards: 19.5 } },
    { playerId: "p3", fullName: "C Three", teamId: "LA", lines: {} }
  ];
  it("holds every player's numbers beside his line, and counts the overs", () => {
    const b = boxScore(SAMPLES[0]!, players);
    expect(b.rows.map((r) => r.playerId)).toEqual(["p1", "p2"]);
    expect(b.rows[0]!.cells).toEqual({ receiving_yards: { value: 40, line: 39.5, over: true }, receptions: { value: 3, line: 2.5, over: true } });
    expect(b.rows[1]!.cells).toEqual({ receiving_yards: { value: 0, line: 19.5, over: false } });
    expect([b.overs, b.lines]).toEqual([2, 3]);
  });
  it("a number with no line is shown and not counted", () => {
    const b = boxScore(SAMPLES[0]!, [{ ...players[0]!, lines: { receptions: 2.5 } }]);
    expect(b.rows[0]!.cells.receiving_yards).toEqual({ value: 40, line: null, over: null });
    expect([b.overs, b.lines]).toEqual([1, 1]);
  });
});
