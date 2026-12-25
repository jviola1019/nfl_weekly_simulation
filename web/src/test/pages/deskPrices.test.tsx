import { renderToStaticMarkup } from "react-dom/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { PropMarket } from "@/lib/deskProps";
import { priceQuote } from "@/lib/odds";

const state = vi.hoisted(() => ({ user: { email: "desk@example.test" } as { email: string } | null, markets: [] as unknown[] }));
vi.mock("next/navigation", () => ({ redirect: (to: string) => { throw new Error(`redirect ${to}`); }, usePathname: () => "/desk/prices" }));
vi.mock("@/lib/auth/requireUser", () => ({ requireUser: async () => state.user }));
vi.mock("@/lib/data/queries", () => ({
  publicSlate: async () => ({
    run: { runId: "r", season: 2026, week: 4, cycleId: "2026-w04-test", dataAsofUtc: "2026-09-27T12:00:00Z" },
    games: [
      { gameId: "g1", awayTeamId: "LA", homeTeamId: "SEA", awayName: "Los Angeles Rams", homeName: "Seattle Seahawks" },
      { gameId: "g2", awayTeamId: "BUF", homeTeamId: "DEN", awayName: "Buffalo Bills", homeName: "Denver Broncos" }
    ]
  }),
  deskProps: async () => state.markets,
  venueNames: async () => ({ a: "Book A", b: "Book B" })
}));

const at = "2026-09-27T10:00:00.000Z";
const market = (prices: PropMarket["prices"]): PropMarket => ({
  gameId: "g1", playerId: "p1", fullName: "A One", position: "WR", teamId: "SEA", marketId: "receiving_yards",
  line: 39.5, projected: 41, chanceOver: 0.52, prices, unpriced: 0, capturedAt: prices.length ? at : null
});
const price = (venueId: string, line: number, american: number, win: number) =>
  priceQuote({ venueId, side: "over", line, priceAmerican: american, capturedAt: at }, { win, push: 0 });
const render = async (query: Record<string, string | string[]> = {}) => {
  const { default: Page } = await import("../../app/desk/prices/page");
  return renderToStaticMarkup(await Page({ searchParams: Promise.resolve(query) }));
};

describe("the desk's prices", () => {
  beforeEach(() => {
    state.user = { email: "desk@example.test" };
    state.markets = [market([price("a", 39.5, -110, 0.52), price("b", 41.5, 110, 0.47)])];
  });

  it("sends an anonymous reader to sign in, before any price is read", async () => {
    state.user = null;
    await expect(render()).rejects.toThrow("redirect /login");
  });

  it("names the best book by value, with its own line and price", async () => {
    const html = await render();
    // Book A: 0.52 * 1.909 - 1 = -0.7%. Book B: 0.47 * 2.1 - 1 = -1.3%.
    expect(html).toContain("A One over 39.5 receiving yards");
    expect(html).toContain("Book A −110");
    expect(html).toContain("−0.7%");
    expect(html).toContain("52% chance, fair at −108");
    expect(html).not.toMatch(/\bundefined\b|NaN/);
  }, 30_000);

  it("compares only the reader's books", async () => {
    const html = await render({ book: "b" });
    expect(html).toContain("A One over 41.5 receiving yards");
    expect(html).toContain("Book B +110");
    expect(html).not.toContain("Book A −110");
  });

  it("ignores a book the run does not know", async () => {
    expect(await render({ book: "nowhere" })).toContain("Book A −110");
  });

  it("lists one game's markets at a time and keeps the reader's books when the game changes", async () => {
    const other = { ...market([price("a", 39.5, -115, 0.5)]), gameId: "g2", playerId: "p2", fullName: "B Two" };
    state.markets = [market([price("a", 39.5, -110, 0.52)]), other];
    const html = await render({ book: "a" });
    expect(html).toContain("Los Angeles Rams at Seattle Seahawks");
    expect(html).not.toContain("Buffalo Bills at Denver Broncos");
    expect(html).toContain('href="/desk/prices?game=g2&amp;book=a#game-prices"');
    const next = await render({ book: "a", game: "g2" });
    expect(next).toContain("Buffalo Bills at Denver Broncos");
    expect(next).toContain('<input type="hidden" name="game" value="g2"/>');
  });

  it("shows the better side of each player's line in the game list, not both", async () => {
    const under = priceQuote({ venueId: "a", side: "under", line: 39.5, priceAmerican: -110, capturedAt: at }, { win: 0.48, push: 0 });
    state.markets = [market([price("a", 39.5, -110, 0.52), under])];
    const list = (await render()).split('data-desk="game-prices"')[1]!;
    expect(list).toContain("A One over 39.5 receiving yards");
    expect(list).not.toContain("A One under 39.5 receiving yards");
  });

  it("says why a run has no price instead of showing an empty table", async () => {
    state.markets = [market([])];
    const html = await render();
    expect(html).toContain('data-desk="no-prices"');
    expect(html).toContain("left out of bundles written in CI");
    state.markets = [];
    expect(await render()).toContain("carries no player props");
  });
});
