/**
 * The desk's player markets: a run's projections, its chances at each line, and the prices it saw,
 * joined into one record per player and market. A quote is valued only with the chance at its own
 * line (R/box_scores.R writes one for every quoted line), never with another line's.
 */
import { priceQuote, type PricedQuote, type QuoteSide } from "./odds";

export interface ProjectionRow {
  gameId: string;
  playerId: string;
  fullName: string;
  position: string | null;
  marketId: string;
  distParams: unknown;
}

export interface LineChance {
  playerId: string;
  marketId: string;
  line: number;
  pOver: number;
  pPush: number;
}

export interface QuoteRow {
  gameId: string;
  playerId: string;
  marketId: string;
  venueId: string;
  side: string;
  line: number | null;
  priceAmerican: number;
  capturedAt: string;
}

export interface PropMarket {
  gameId: string;
  playerId: string;
  fullName: string;
  position: string | null;
  teamId: string;
  marketId: string;
  line: number | null;
  projected: number | null;
  chanceOver: number | null;
  prices: PricedQuote[];
  /** Quotes at a line the run has no chance for. */
  unpriced: number;
  /** The newest capture among its prices. */
  capturedAt: string | null;
}

export const MARKET_LABELS: Record<string, string> = {
  passing_yards: "passing yards",
  rushing_yards: "rushing yards",
  receiving_yards: "receiving yards",
  receptions: "catches",
  anytime_td: "touchdown"
};

export function marketLabel(id: string): string {
  return MARKET_LABELS[id] ?? id.replaceAll("_", " ");
}

const SIDES: ReadonlySet<string> = new Set<QuoteSide>(["over", "under", "yes", "no"]);
const num = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);
const lineKey = (playerId: string, marketId: string, line: number) => `${playerId}|${marketId}|${line}`;

/** Each book's latest capture for this market, with every line it offered at that moment. */
function latest(quotes: readonly QuoteRow[]): QuoteRow[] {
  const newest = new Map<string, string>();
  for (const q of quotes) if (q.capturedAt > (newest.get(q.venueId) ?? "")) newest.set(q.venueId, q.capturedAt);
  return quotes.filter((q) => q.capturedAt === newest.get(q.venueId));
}

export function assembleProps(projections: readonly ProjectionRow[], chances: readonly LineChance[], quotes: readonly QuoteRow[]): PropMarket[] {
  const chanceAt = new Map(chances.map((c) => [lineKey(c.playerId, c.marketId, c.line), c]));
  const quotesOf = new Map<string, QuoteRow[]>();
  for (const q of quotes) {
    const key = `${q.gameId}|${q.playerId}|${q.marketId}`;
    quotesOf.set(key, [...(quotesOf.get(key) ?? []), q]);
  }
  return projections.map((p) => {
    const d = (p.distParams ?? {}) as Record<string, unknown>;
    const line = num(d.line);
    const seen = latest(quotesOf.get(`${p.gameId}|${p.playerId}|${p.marketId}`) ?? []);
    const prices: PricedQuote[] = [];
    let unpriced = 0;
    for (const q of seen) {
      const c = q.line === null ? undefined : chanceAt.get(lineKey(q.playerId, q.marketId, q.line));
      if (!c || !SIDES.has(q.side)) {
        unpriced += 1;
        continue;
      }
      const above = q.side === "over" || q.side === "yes";
      const quote = { venueId: q.venueId, side: q.side as QuoteSide, line: q.line, priceAmerican: q.priceAmerican, capturedAt: q.capturedAt };
      prices.push(priceQuote(quote, { win: above ? c.pOver : 1 - c.pOver - c.pPush, push: c.pPush }));
    }
    return {
      gameId: p.gameId, playerId: p.playerId, fullName: p.fullName, position: p.position,
      teamId: typeof d.team_id === "string" ? d.team_id : "", marketId: p.marketId,
      line, projected: num(d.median),
      chanceOver: line === null ? null : (chanceAt.get(lineKey(p.playerId, p.marketId, line))?.pOver ?? null),
      prices, unpriced,
      capturedAt: prices.reduce<string | null>((a, q) => (a === null || q.capturedAt > a ? q.capturedAt : a), null)
    };
  });
}

/** "over 39.5 receiving yards", "touchdown", "no touchdown" */
export function betLabel(marketId: string, side: QuoteSide, line: number | null): string {
  if (side === "yes") return marketLabel(marketId);
  if (side === "no") return `no ${marketLabel(marketId)}`;
  return `${side} ${line} ${marketLabel(marketId)}`;
}
