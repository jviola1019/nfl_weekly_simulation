/**
 * Odds arithmetic for the private desk: what a price pays, what it is worth against our chance, and
 * which book tends to be cheapest. Pure functions over quotes and chances that a run already carries;
 * nothing here fetches a price or decides a stake.
 *
 * "Value" is what one unit returns on average above or below itself, if our chance is right. It is a
 * statement about the price, not evidence that the chance is right (docs/EVIDENCE_LEDGER.md).
 */
export type QuoteSide = "over" | "under" | "yes" | "no";

export interface Quote {
  venueId: string;
  side: QuoteSide;
  /** Null for a yes-or-no market. */
  line: number | null;
  priceAmerican: number;
  capturedAt: string;
}

/** Our chance that a quote wins and that it pushes (its stake returned). */
export interface Chance {
  win: number;
  push: number;
}

export interface PricedQuote extends Quote, Chance {
  value: number;
}

export function decimalOdds(american: number): number {
  if (!Number.isFinite(american) || Math.abs(american) < 100) throw new Error(`${american} is not an American price`);
  return american > 0 ? 1 + american / 100 : 1 - 100 / american;
}

/** The American price at which a chance neither gains nor loses; null at 0 and 1, which have none. */
export function fairAmerican(p: number): number | null {
  if (!(p > 0 && p < 1)) return null;
  return p > 0.5 ? -Math.round((100 * p) / (1 - p)) : Math.round((100 * (1 - p)) / p);
}

/** A two-way price with its margin removed in proportion. `margin` is the share of all stakes the book keeps. */
export function noVigPair(over: number, under: number): { over: number; under: number; margin: number } {
  const o = 1 / decimalOdds(over);
  const u = 1 / decimalOdds(under);
  return { over: o / (o + u), under: u / (o + u), margin: 1 - 1 / (o + u) };
}

export function priceQuote(quote: Quote, chance: Chance): PricedQuote {
  return { ...quote, ...chance, value: chance.win * decimalOdds(quote.priceAmerican) + chance.push - 1 };
}

const byValue = (a: PricedQuote, b: PricedQuote) => b.value - a.value || (a.venueId < b.venueId ? -1 : a.venueId > b.venueId ? 1 : 0);

/** Best value first. Lines differ between books, so the best price is not always the biggest number. */
export function rankPrices(quotes: readonly PricedQuote[], venues?: ReadonlySet<string>): PricedQuote[] {
  return quotes.filter((q) => !venues || venues.has(q.venueId)).sort(byValue);
}

export function bestPrice(quotes: readonly PricedQuote[], venues?: ReadonlySet<string>): PricedQuote | null {
  return rankPrices(quotes, venues)[0] ?? null;
}

export interface BookRow {
  venueId: string;
  bets: number;
  /** What a unit bet loses on average over everything the book quotes here. */
  cost: number;
  /** How many of those bets had the best price of all books; a tie counts in shares. */
  best: number;
}

const TIE = 1e-9;

/** Each book over the same markets, cheapest first. One market is one player's number, both sides, at every book. */
export function bookReport(markets: readonly (readonly PricedQuote[])[]): BookRow[] {
  const rows = new Map<string, { bets: number; cost: number; best: number }>();
  for (const market of markets) {
    for (const side of new Set(market.map((q) => q.side))) {
      const quotes = market.filter((q) => q.side === side);
      if (new Set(quotes.map((q) => q.venueId)).size < 2) continue;
      const top = Math.max(...quotes.map((q) => q.value));
      const leaders = quotes.filter((q) => q.value > top - TIE).length;
      for (const q of quotes) {
        const row = rows.get(q.venueId) ?? { bets: 0, cost: 0, best: 0 };
        rows.set(q.venueId, { bets: row.bets + 1, cost: row.cost - q.value, best: row.best + (q.value > top - TIE ? 1 / leaders : 0) });
      }
    }
  }
  return [...rows]
    .map(([venueId, r]) => ({ venueId, bets: r.bets, cost: Number((r.cost / r.bets).toFixed(12)), best: r.best }))
    .sort((a, b) => a.cost - b.cost || (a.venueId < b.venueId ? -1 : 1));
}

/** The ruler's range: 14 cents lost to 6 cents gained on the dollar, with a fair price at 70% of its width. */
const RULER_LOW = -0.14;
const RULER_HIGH = 0.06;

/** Where a value sits on the ruler, in percent; beyond the range it stays at the end. */
export function rulerPosition(value: number): number {
  const at = (100 * (value - RULER_LOW)) / (RULER_HIGH - RULER_LOW);
  return Math.min(98.5, Math.max(1.5, at));
}
