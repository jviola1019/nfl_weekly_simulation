import { z } from "zod";
import { type Play, PLAY_CLASSES, PLAY_OUTCOMES } from "@/lib/simGames";

/* Apart from simGames.ts so that the replay, which runs in the browser, does not carry the validator with it. */

/** quarter, seconds left in it, ball (0 away, 1 home), down, distance, yards to the end zone, class, yards, outcome, player, passer, flags (1 complete, 2 sack), score after */
const PLAY_ROW = z.tuple([
  z.number().int().min(1).max(5), z.number().int().min(0).max(900), z.number().int().min(0).max(1), z.number().int().min(1).max(4), z.number().int().min(1).max(99),
  z.number().int().min(1).max(99), z.number().int().min(0).max(PLAY_CLASSES.length - 1), z.number().int().min(-99).max(99), z.number().int().min(0).max(PLAY_OUTCOMES.length - 1),
  z.string().nullable(), z.string().nullable(), z.number().int().min(0).max(3), z.number().int().min(0), z.number().int().min(0)
]);

/** The stored rows as plays; null when any row is not what the contract says, so a broken game is never half drawn. */
export function parsePlays(raw: unknown): Play[] | null {
  const rows = z.array(PLAY_ROW).min(1).safeParse(raw);
  if (!rows.success) return null;
  return rows.data.map(([quarter, seconds, ball, down, distance, toGoal, cls, yards, outcome, player, passer, flags, away, home]) => ({
    quarter, seconds, ball: ball === 1 ? "home" : "away", down, distance, toGoal, kind: PLAY_CLASSES[cls]!, yards, outcome: PLAY_OUTCOMES[outcome]!,
    player, passer, complete: (flags & 1) === 1, sack: (flags & 2) === 2, away, home
  }));
}
