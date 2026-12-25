/**
 * Simulated games kept whole: the score and every player's numbers from the same trial, so one
 * simulation can be read as a box score against the betting lines. A run keeps a sample of its trials
 * (R/sim_bundle.R, SB_BOX_SCORES), not all of them; the shares below are of that sample.
 */
export interface SimSample {
  simNo: number;
  homeScore: number;
  awayScore: number;
  /** player id, then market id, then the number; a yes-or-no market holds the count (touchdowns). */
  stats: Record<string, Record<string, number>>;
}

export type SampleStat = { kind: "margin" } | { kind: "total" } | { kind: "player"; playerId: string; marketId: string };

/** The sample's number for a stat; null when the run has none (never 0, which is a result). */
export function statOf(sample: SimSample, by: SampleStat): number | null {
  if (by.kind === "margin") return sample.homeScore - sample.awayScore;
  if (by.kind === "total") return sample.homeScore + sample.awayScore;
  return sample.stats[by.playerId]?.[by.marketId] ?? null;
}

/** Highest first; ties keep simulation order, so the wall is the same on every render. */
export function sortSamples(samples: readonly SimSample[], by: SampleStat): SimSample[] {
  const value = (s: SimSample) => statOf(s, by) ?? Number.NEGATIVE_INFINITY;
  return [...samples].sort((a, b) => value(b) - value(a) || a.simNo - b.simNo);
}

/** The shares above and below a line; a number equal to the line is on neither side. */
export function shareOver(samples: readonly SimSample[], by: SampleStat, line: number): { over: number; under: number; n: number } {
  const values = samples.map((s) => statOf(s, by)).filter((v) => v !== null);
  const n = values.length;
  if (n === 0) return { over: 0, under: 0, n };
  return { over: values.filter((v) => v > line).length / n, under: values.filter((v) => v < line).length / n, n };
}

/** The samples either side of one on the wall; null when it is not there. */
export function neighbours(order: readonly SimSample[], simNo: number): { previous: number | null; next: number | null; index: number } | null {
  const index = order.findIndex((s) => s.simNo === simNo);
  if (index < 0) return null;
  return { previous: order[index - 1]?.simNo ?? null, next: order[index + 1]?.simNo ?? null, index };
}

export interface SamplePlayer {
  playerId: string;
  fullName: string;
  teamId: string;
  /** market id, then the line his numbers are read against. */
  lines: Record<string, number>;
}

export interface BoxCell {
  value: number;
  line: number | null;
  over: boolean | null;
}

export interface BoxScore {
  rows: Array<{ playerId: string; fullName: string; teamId: string; cells: Record<string, BoxCell> }>;
  overs: number;
  lines: number;
}

export function boxScore(sample: SimSample, players: readonly SamplePlayer[]): BoxScore {
  let overs = 0;
  let lines = 0;
  const rows = players.flatMap((p) => {
    const stats = sample.stats[p.playerId];
    if (!stats) return [];
    const cells = Object.fromEntries(
      Object.entries(stats).map(([marketId, value]) => {
        const line = p.lines[marketId] ?? null;
        const over = line === null ? null : value > line;
        if (over !== null) lines += 1;
        if (over) overs += 1;
        return [marketId, { value, line, over }];
      })
    );
    return [{ playerId: p.playerId, fullName: p.fullName, teamId: p.teamId, cells }];
  });
  return { rows, overs, lines };
}
