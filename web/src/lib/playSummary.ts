import { z } from "zod";

/** What a matchup's simulated plays add up to (bundle table play_summaries, R/play_bundle.R). Unvalidated research output. */
const share = z.number().min(0).max(1);
const period = z.object({ id: z.enum(["q1", "q2", "q3", "q4", "h1", "h2"]), away: z.number(), home: z.number(), away_ahead: share, level: share, home_ahead: share, margin: z.number(), total: z.number() });
const driveEnds = z.object({ touchdown: z.number(), field_goal: z.number(), missed_field_goal: z.number(), punt: z.number(), turnover: z.number(), downs: z.number(), end_of_half: z.number() });

const SUMMARY = z.object({
  engine: z.string(), status: z.literal("unvalidated"), sims: z.number().int().positive(), effective_share: share,
  periods: z.array(period).length(6),
  drives: z.object({ away: driveEnds, home: driveEnds }),
  holds: z.object({ q1: share.nullable(), q2: share.nullable(), q3: share.nullable() }),
  live: z.array(z.object({ left: z.number().int(), a: z.number(), b: z.number(), c: z.number() })).min(2),
  scorers: z.object({ players: z.array(z.object({ player_id: z.string(), side: z.enum(["away", "home"]), first: share, anytime: share })), first_other: share, none: share }).nullable().optional()
});
export type PlaySummary = z.infer<typeof SUMMARY>;
export type LiveCurve = PlaySummary["live"];

/** The stored summary, or null when it is not what the contract says. */
export function parseSummary(raw: unknown): PlaySummary | null {
  const s = SUMMARY.safeParse(raw);
  return s.success ? s.data : null;
}

/**
 * The home team's chance to win with `left` seconds to play. Each stored moment has its own curve in the
 * score and the ball; between two moments the log-odds are interpolated. Past the last
 * stored moment they grow until, at 0:00, the score decides.
 */
export function liveChance(live: LiveCurve, left: number, homeLead: number, ball: "away" | "home"): number {
  if (left <= 0) return homeLead > 0 ? 1 : homeLead < 0 ? 0 : 0.5;
  const rows = [...live].sort((x, y) => y.left - x.left);
  const odds = (r: LiveCurve[number]) => r.a + r.b * homeLead + r.c * (ball === "home" ? 1 : -1);
  const first = rows[0]!;
  const last = rows[rows.length - 1]!;
  let z = left >= first.left ? odds(first) : odds(last);
  for (let i = 0; i + 1 < rows.length; i++) {
    const hi = rows[i]!;
    const lo = rows[i + 1]!;
    if (left <= hi.left && left >= lo.left) {
      const u = (hi.left - left) / (hi.left - lo.left);
      z = odds(hi) * (1 - u) + odds(lo) * u;
      break;
    }
  }
  // Past the last stored moment a lead grows safer as the square root of the time left shrinks
  if (left < last.left) z *= Math.sqrt(last.left / left);
  return 1 / (1 + Math.exp(-z));
}
