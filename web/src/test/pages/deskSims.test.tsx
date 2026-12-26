import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";

const kept = vi.hoisted(() => ({ games: 0, boxes: false }));
vi.mock("@/lib/auth/requireUser", () => ({ requireUser: async () => ({ email: "desk@example.test" }) }));
vi.mock("@/lib/data/queries", () => ({
  publicSlate: async () => ({
    run: { runId: "r", season: 2026, week: 4, cycleId: "2026-w04-test", dataAsofUtc: "2026-09-27T12:00:00Z" },
    games: [
      { gameId: "g0", awayTeamId: "GB", homeTeamId: "CHI", awayName: "Green Bay Packers", homeName: "Chicago Bears" },
      { gameId: "g1", awayTeamId: "LA", homeTeamId: "SEA", awayName: "Los Angeles Rams", homeName: "Seattle Seahawks" }
    ]
  }),
  deskProps: async () => [
    { gameId: "g1", playerId: "p1", fullName: "A One", position: "WR", teamId: "SEA", marketId: "receiving_yards", line: 39.5, projected: 41, chanceOver: 0.52, prices: [], unpriced: 0, capturedAt: null }
  ],
  keptGames: async () => ({ ...kept }),
  deskSamples: async () => [
    { simNo: 1, homeScore: 20, awayScore: 17, stats: { p1: { receiving_yards: 40 } } },
    { simNo: 2, homeScore: 10, awayScore: 24, stats: { p1: { receiving_yards: 12 } } },
    { simNo: 3, homeScore: 31, awayScore: 28, stats: { p1: { receiving_yards: 77 } } },
    { simNo: 4, homeScore: 3, awayScore: 9, stats: { p1: { receiving_yards: 25 } } }
  ]
}));
const render = async (query: Record<string, string> = {}) => {
  const { default: Page } = await import("../../app/desk/sims/page");
  return renderToStaticMarkup(await Page({ searchParams: Promise.resolve(query) }));
};

describe("the desk's simulations", () => {
  it("offers only games that kept simulations, and opens the middle one", async () => {
    const html = await render();
    expect(html).toContain("LA at SEA");
    expect(html).not.toContain("GB at CHI");
    expect(html).toContain("4 simulated games");
    // by home margin: +3 (sim 1), +3 (sim 3), -6 (sim 4), -14 (sim 2); the middle is sim 4
    expect(html).toContain("Los Angeles Rams 9, Seattle Seahawks 3");
    expect(html).toMatch(/<strong>50%<\/strong> Seattle Seahawks win/);
  }, 30_000);

  it("sorts the wall by a player's line and shows the picked game's box score", async () => {
    const html = await render({ by: "p1:receiving_yards", sim: "3" });
    expect(html).toMatch(/<strong>50%<\/strong> A One over 39.5 receiving yards/);
    expect(html).toContain("Los Angeles Rams 28, Seattle Seahawks 31");
    expect(html).toContain("1 of 1 player lines went over");
    expect(html.match(/data-over="true"[^>]*x=/g)).toHaveLength(2);
    expect(html).toContain("over 39.5");
  });

  it("says whether teammates' numbers add up, by where the box score came from", async () => {
    expect(await render()).toContain("need not add up to its passing yards");
    expect(await render()).not.toContain("/games/g1/sim");
    expect(await render()).not.toContain("failed its tests");
    Object.assign(kept, { games: 24, boxes: true });
    const html = await render();
    expect(html).toContain("Every number comes from the same simulated plays");
    expect(html).toContain("engine failed its tests");
    expect(html).not.toContain("need not add up");
    expect(html).toContain('href="/games/g1/sim"');
    Object.assign(kept, { games: 0, boxes: false });
  });

  it("steps along the wall, and has no previous game at its start", async () => {
    const html = await render({ by: "p1:receiving_yards", sim: "3" });
    expect(html).not.toContain("Previous game");
    expect(html).toMatch(/href="[^"]*sim=1"[^>]*>Next game/);
  });

  it("falls back to a real choice when the address names an unknown one", async () => {
    const html = await render({ game: "nope", by: "nope:nope", sim: "999" });
    expect(html).toContain("Los Angeles Rams 9, Seattle Seahawks 3");
    expect(html).not.toMatch(/\bundefined\b|NaN/);
  });
});
