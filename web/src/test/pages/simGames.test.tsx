import { readFileSync } from "node:fs";
import { join } from "node:path";
import { renderToStaticMarkup } from "react-dom/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { parseSummary } from "@/lib/playSummary";
import { parsePlays } from "@/lib/parsePlays";
import { FIXTURE_BUNDLES } from "@/test/pg";

const read = (table: string) => JSON.parse(readFileSync(join(FIXTURE_BUNDLES, "weekly-sim-2024-w15", `${table}.json`), "utf8")) as Record<string, unknown>[];
const games = read("sim_games").filter((g) => g.game_id === "2024_15_LA_SF");
const summary = read("play_summaries").find((g) => g.game_id === "2024_15_LA_SF")!.summary;
const state = vi.hoisted(() => ({ empty: false, broken: false }));

vi.mock("next/navigation", () => ({ notFound: () => { throw new Error("not found"); }, usePathname: () => "/" }));
vi.mock("@/lib/data/queries", () => ({
  publicGame: async (id: string) => ({
    run: { runId: "r", season: 2024, week: 15, cycleId: "c", dataAsofUtc: "2026-10-03T12:00:00Z", nSims: 20000 },
    game: id === "2024_15_LA_SF" ? { gameId: id, awayTeamId: "LA", homeTeamId: "SF", awayName: "Los Angeles Rams", homeName: "San Francisco 49ers", neutral: false } : null
  }),
  simulatedGames: async (_run: string, _id: string, sim: number) => {
    if (state.empty) return { list: [], chosen: null, plays: null, summary: null };
    const list = games.map((g) => ({ simNo: g.sim_no as number, awayScore: g.away_score as number, homeScore: g.home_score as number }));
    const chosen = list.find((g) => g.simNo === sim) ?? list[0]!;
    return { list, chosen, plays: state.broken ? null : parsePlays(games.find((g) => g.sim_no === chosen.simNo)!.plays), summary: parseSummary(summary) };
  },
  playerNames: async (ids: string[]) => Object.fromEntries(ids.map((i) => [i, `Fixture ${i}`]))
}));
const render = async (query: Record<string, string> = {}, id = "2024_15_LA_SF") => {
  const { default: Page } = await import("../../app/games/[id]/sim/page");
  return renderToStaticMarkup(await Page({ params: Promise.resolve({ id }), searchParams: Promise.resolve(query) }));
};

describe("the simulated games page", () => {
  beforeEach(() => {
    state.empty = false;
    state.broken = false;
  });

  it("draws the chosen game's first snap and writes every play in words, before any script runs", async () => {
    const html = await render({ sim: "2" });
    const g = games.find((x) => x.sim_no === 2)!;
    expect(html).toContain(`Game 2 of ${games.length}: LA ${g.away_score}, SF ${g.home_score}`);
    expect(html).toContain('data-replay="field"');
    expect(html).toContain("Snap 1 of");
    const list = html.split('data-sim="play-list"')[1]!.split('id="live"')[0]!;
    expect((list.match(/ at (LA|SF|midfield)/g) ?? []).length).toBe((g.plays as unknown[]).length);
    expect(html).not.toMatch(/\bundefined\b|NaN/);
  }, 30_000);

  it("lists the likeliest first scorer first", async () => {
    const table = (await render()).split('id="touchdowns"')[1]!.split("Anyone else")[0]!;
    const first = [...table.matchAll(/<td>([\d.]+)%<\/td><td>\d+%<\/td>/g)].map((m) => Number(m[1]));
    expect(first.length).toBeGreaterThan(3);
    expect(first).toEqual([...first].sort((a, b) => b - a));
  });

  it("says it is unvalidated and that no game happened", async () => {
    const html = await render();
    expect(html).toContain("Unvalidated research model");
    expect(html).toContain("None of these games happened");
  });

  it("says what the engine's tests found, before anything it simulated", async () => {
    const html = await render();
    const notice = html.indexOf("failed its tests");
    expect(notice).toBeGreaterThan(-1);
    expect(notice).toBeLessThan(html.indexOf('data-replay="field"'));
    expect(html).toContain("42 of 44 checks on 2023 and on 2022");
    // each miss is named, and so is the scorers' own test
    const text = html.slice(notice, html.indexOf('data-replay="field"'));
    for (const miss of ["too few possessions", "too many turnovers", "second-quarter points", "calibration of its live chances", "13 of 15 checks on 2024"]) expect(text).toContain(miss);
    const scorers = html.split('id="touchdowns"')[1]!;
    for (const miss of ["not reliably better", "fewer scorers than there were"]) expect(scorers).toContain(miss);
  });

  it("shows no price, pick or stake", async () => {
    const text = (await render()).replace(/<[^>]+>/g, " ");
    expect(text).not.toMatch(/[+−-]\d{3,}\b|\bstake\b|\bbet\b|\bodds\b|\bpayout\b|\bfair price\b/i);
  });

  it("answers for the score and time in the address, and clamps nonsense", async () => {
    const chance = (html: string) => Number(/data-sim="chance"[^>]*><span[^>]*><span[^>]*>SF (\d+)%/.exec(html)![1]);
    const up = chance(await render({ home: "28", away: "7", quarter: "4", minutes: "2", ball: "home" }));
    const down = chance(await render({ home: "7", away: "28", quarter: "4", minutes: "2", ball: "away" }));
    expect(up).toBeGreaterThan(90);
    expect(down).toBeLessThan(10);
    expect(await render({ home: "-5", away: "x", quarter: "9", minutes: "400", ball: "nobody" })).toContain("at LA 14, SF 0 with 15:00 left in the 4th quarter and SF ball");
  });

  it("explains an empty run and a broken game instead of drawing part of one", async () => {
    state.broken = true;
    expect(await render()).toContain("One of its plays failed validation");
    state.empty = true;
    const html = await render();
    expect(html).toContain("No simulated games in this run");
    expect(html).not.toContain('data-sim="chance"');
  });

  it("is not found for a game outside the run", async () => {
    await expect(render({}, "2024_15_BUF_DET")).rejects.toThrow("not found");
    await expect(render({}, "nope")).rejects.toThrow("not found");
  });
});
