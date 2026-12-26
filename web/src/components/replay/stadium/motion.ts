import { endSpot, lineToGain, type Play, spot } from "@/lib/simGames";

/**
 * What the stadium needs to act out one snap. Places run along the field from -50 (the away team's
 * goal line) to 50 (the home team's), like the flat field, so the away team always moves right.
 * The simulation knows the line, the yards and the result. How the players move, and how far across
 * the field, is illustration: it is made up here, the same way every time a snap is replayed.
 */
export type MotionKind = "run" | "catch" | "incomplete" | "interception" | "sack" | "good" | "missed" | "punt" | "still";

export interface Motion {
  kind: MotionKind;
  offense: "away" | "home";
  direction: 1 | -1;
  from: number;
  to: number;
  /** Null when the goal line comes first. */
  firstDown: number | null;
  scores: boolean;
  /** Where across the field the snap is, and where the play goes, in yards from the middle. */
  hash: number;
  lane: number;
  /** Yards the pass travels past the line. */
  air: number;
  seconds: number;
  seed: number;
}

/** A fixed "random" number from 0 to 1 for a snap, so that a replay never changes. */
export function steady(index: number, salt: number): number {
  const x = Math.sin(index * 127.1 + salt * 311.7) * 43758.5453;
  return x - Math.floor(x);
}

function kindOf(p: Play): MotionKind {
  switch (p.kind) {
    case "run":
      return "run";
    case "pass":
      return p.sack ? "sack" : p.complete ? "catch" : p.outcome === "turnover" || p.outcome === "defense_touchdown" ? "interception" : "incomplete";
    case "field_goal":
      return p.outcome === "field_goal" ? "good" : "missed";
    case "punt":
      return "punt";
    default:
      return "still";
  }
}

const PUNT_YARDS = 42;
const clamp = (x: number, low: number, high: number) => Math.min(high, Math.max(low, x));

export function snapMotion(p: Play, index: number): Motion {
  const kind = kindOf(p);
  const direction = p.ball === "away" ? 1 : -1;
  const from = spot(p) - 50;
  const gain = lineToGain(p);
  const scores = p.outcome === "touchdown";
  const hash = (steady(index, 1) - 0.5) * 6.2;
  const side = steady(index, 4) < 0.5 ? -1 : 1;
  const moved = kind === "punt" ? clamp(from + direction * PUNT_YARDS, -52, 52) : endSpot(p) - 50;
  return {
    kind, offense: p.ball, direction, from,
    to: scores ? direction * 54 : moved,
    firstDown: p.distance >= p.toGoal ? null : gain - 50,
    scores, hash,
    lane: clamp(hash + side * (kind === "run" ? 2 + steady(index, 5) * 7 : 4 + steady(index, 5) * 13), -24, 24),
    air: kind === "catch" ? Math.max(-3, Math.min(p.yards, p.yards * 0.45 + 3)) : kind === "interception" ? 14 + steady(index, 6) * 10 : 6 + steady(index, 6) * 12,
    seconds: kind === "run" ? 2 + Math.min(1.4, Math.abs(p.yards) * 0.04) : kind === "catch" ? 2.5 : kind === "punt" ? 2.6 : kind === "still" ? 1 : 2.2,
    seed: index
  };
}
