import { describe, expect, it } from "vitest";
import { assembleProps, type LineChance, type ProjectionRow, type QuoteRow } from "./deskProps";

const projection: ProjectionRow = {
  gameId: "g1", playerId: "p1", fullName: "A One", position: "WR", marketId: "receiving_yards",
  distParams: { team_id: "SEA", line: 39.5, median: 41, mean: 44.2, status: "unvalidated" }
};
const chances: LineChance[] = [
  { playerId: "p1", marketId: "receiving_yards", line: 39.5, pOver: 0.52, pPush: 0 },
  { playerId: "p1", marketId: "receiving_yards", line: 41, pOver: 0.48, pPush: 0.04 }
];
const quote = (o: Partial<QuoteRow>): QuoteRow => ({
  gameId: "g1", playerId: "p1", marketId: "receiving_yards", venueId: "book_a", side: "over", line: 39.5, priceAmerican: -110,
  capturedAt: "2026-12-25T16:00:00.000Z", ...o
});

describe("a player's market with its prices", () => {
  it("carries the engine's line, projection and chance", () => {
    const [m] = assembleProps([projection], chances, []);
    expect(m).toMatchObject({ fullName: "A One", teamId: "SEA", line: 39.5, projected: 41, chanceOver: 0.52, prices: [], capturedAt: null });
  });

  it("prices each quote with the chance at that quote's own line, push included", () => {
    const [m] = assembleProps([projection], chances, [quote({ line: 41 }), quote({ line: 41, side: "under" })]);
    const over = m!.prices.find((p) => p.side === "over")!;
    const under = m!.prices.find((p) => p.side === "under")!;
    expect([over.win, over.push]).toEqual([0.48, 0.04]);
    expect(under.win).toBeCloseTo(0.48, 12);
    expect(over.value).toBeCloseTo(0.48 * (210 / 110) + 0.04 - 1, 12);
  });

  it("never prices a quote off another line: without a chance at its line it is counted, not valued", () => {
    const [m] = assembleProps([projection], chances, [quote({ line: 44.5 })]);
    expect(m!.prices).toEqual([]);
    expect(m!.unpriced).toBe(1);
  });

  it("keeps each book's latest capture only, with every line it offered then", () => {
    const [m] = assembleProps([projection], chances, [
      quote({ priceAmerican: -150, capturedAt: "2026-12-25T10:00:00.000Z" }),
      quote({ priceAmerican: -105 }),
      quote({ priceAmerican: 100, line: 41 }),
      quote({ venueId: "book_b", priceAmerican: -120, capturedAt: "2026-12-25T09:00:00.000Z" })
    ]);
    expect(m!.prices.map((p) => [p.venueId, p.line, p.priceAmerican]).sort()).toEqual([["book_a", 39.5, -105], ["book_a", 41, 100], ["book_b", 39.5, -120]]);
    expect(m!.capturedAt).toBe("2026-12-25T16:00:00.000Z");
  });

  it("a touchdown market has yes and no sides", () => {
    const td: ProjectionRow = { ...projection, marketId: "anytime_td", distParams: { team_id: "SEA", line: 0.5, median: 0, mean: 0.4 } };
    const [m] = assembleProps([td], [{ playerId: "p1", marketId: "anytime_td", line: 0.5, pOver: 0.3, pPush: 0 }], [
      quote({ marketId: "anytime_td", side: "yes", line: 0.5, priceAmerican: 250 }),
      quote({ marketId: "anytime_td", side: "no", line: 0.5, priceAmerican: -400 })
    ]);
    expect(m!.prices.map((p) => [p.side, Number(p.win.toFixed(6))])).toEqual([["yes", 0.3], ["no", 0.7]]);
  });
});
