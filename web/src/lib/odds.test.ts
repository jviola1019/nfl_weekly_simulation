import { describe, expect, it } from "vitest";
import { bestPrice, bookReport, decimalOdds, fairAmerican, noVigPair, priceQuote, rulerPosition, type Quote } from "./odds";

const quote = (o: Partial<Quote>): Quote => ({ venueId: "a", side: "over", line: 19.5, priceAmerican: -110, capturedAt: "2026-12-25T16:55:00Z", ...o });

describe("American prices", () => {
  it("become decimal payouts", () => {
    expect(decimalOdds(150)).toBeCloseTo(2.5, 12);
    expect(decimalOdds(-200)).toBeCloseTo(1.5, 12);
    expect(decimalOdds(100)).toBe(2);
    expect(decimalOdds(-100)).toBe(2);
  });

  it("between -100 and +100 are not prices", () => {
    for (const bad of [0, 99, -99, Number.NaN]) expect(() => decimalOdds(bad)).toThrow(/not an American price/);
  });

  it("a chance has one fair price, and none at 0 or 1", () => {
    expect(fairAmerican(0.5)).toBe(100);
    expect(fairAmerican(0.6)).toBe(-150);
    expect(fairAmerican(0.25)).toBe(300);
    expect(fairAmerican(0)).toBeNull();
    expect(fairAmerican(1)).toBeNull();
  });
});

describe("a two-way price", () => {
  it("splits into no-vig chances that sum to one, and the book's margin", () => {
    const r = noVigPair(-110, -110);
    expect(r.over).toBeCloseTo(0.5, 12);
    expect(r.over + r.under).toBeCloseTo(1, 12);
    expect(r.margin).toBeCloseTo(1 - 1 / (2 * (110 / 210)), 12);
  });
});

describe("pricing a quote", () => {
  it("values it at what a unit returns above or below itself", () => {
    expect(priceQuote(quote({ priceAmerican: 150 }), { win: 0.4, push: 0 }).value).toBeCloseTo(0, 12);
    expect(priceQuote(quote({ priceAmerican: -110 }), { win: 0.5, push: 0 }).value).toBeCloseTo(0.5 * (210 / 110) - 1, 12);
  });

  it("returns the stake on a push", () => {
    expect(priceQuote(quote({ priceAmerican: 100, line: 20 }), { win: 0.45, push: 0.1 }).value).toBeCloseTo(0, 12);
  });
});

describe("the best price", () => {
  const at = (venueId: string, value: number, line = 19.5) => ({ ...quote({ venueId, line }), win: 0.5, push: 0, value });
  it("is the best value, not the best number: an easier line can beat a better payout", () => {
    expect(bestPrice([at("a", -0.05), at("b", 0.01, 17.5), at("c", -0.02)])?.venueId).toBe("b");
  });
  it("looks only at the reader's own books", () => {
    expect(bestPrice([at("a", -0.05), at("b", 0.01)], new Set(["a"]))?.venueId).toBe("a");
    expect(bestPrice([at("b", 0.01)], new Set(["a"]))).toBeNull();
  });
  it("breaks a tie by venue name, so a page renders the same twice", () => {
    expect(bestPrice([at("b", 0), at("a", 0)])?.venueId).toBe("a");
  });
});

describe("the book report", () => {
  const p = (venueId: string, side: "over" | "under", value: number) => ({ ...quote({ venueId, side }), win: 0.5, push: 0, value });
  const markets = [
    [p("a", "over", -0.02), p("a", "under", -0.04), p("b", "over", -0.05), p("b", "under", -0.05)],
    [p("a", "over", -0.03), p("a", "under", -0.03), p("b", "over", -0.01), p("b", "under", -0.09)]
  ];
  it("ranks books by the average cost of a bet, and counts how often each is best", () => {
    expect(bookReport(markets)).toEqual([
      { venueId: "a", bets: 4, cost: 0.03, best: 3 },
      { venueId: "b", bets: 4, cost: 0.05, best: 1 }
    ]);
  });
  it("splits a tie for best", () => {
    const tied = [[p("a", "over", -0.02), p("b", "over", -0.02), p("a", "under", -0.02), p("b", "under", -0.02)]];
    expect(bookReport(tied).map((r) => r.best)).toEqual([1, 1]);
  });
  it("leaves out a market only one book quotes: there is nothing to compare", () => {
    expect(bookReport([[p("a", "over", -0.02), p("a", "under", -0.02)]])).toEqual([]);
  });
});

describe("the ruler", () => {
  it("puts a fair price at the same place on every row and keeps every tick on the strip", () => {
    expect(rulerPosition(0)).toBeCloseTo(70, 12);
    expect(rulerPosition(-0.14)).toBeGreaterThan(0);
    expect(rulerPosition(-5)).toBe(rulerPosition(-0.14));
    expect(rulerPosition(5)).toBeLessThan(100);
  });
});
