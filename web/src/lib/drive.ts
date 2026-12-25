/**
 * A pick drawn as a drive (design: docs/superpowers/specs/2026-12-25-drives-and-score-fit-design.md).
 * The end zone is the number the pick has to reach (an over) or be kept out of (an under), and
 * the quarters are the downs. Pure functions, no React: the strip and any page text share them.
 */
export type PickSide = "over" | "under";
export type Down = 1 | 2 | 3 | 4;

export interface Drive {
  /** The whole number that decides the pick: an over wins at target or more, an under loses there. */
  target: number;
  side: PickSide;
  /** The number so far. Null when no source has it; it is then shown as missing, never as 0. */
  current: number | null;
  /** The quarter now being played (after the half, the third). Overtime stays at the fourth. */
  down: Down;
  final: boolean;
  /** True for yards: a later play can lose them, so passing the number decides nothing until the end. */
  canFall?: boolean;
  /** Singular and plural, e.g. ["yard", "yards"]. */
  unit: [string, string];
}

export type DriveState = "unknown" | "running" | "past" | "reached" | "short" | "held" | "broken";

const DOWNS: Record<Down, string> = { 1: "1st", 2: "2nd", 3: "3rd", 4: "4th" };

export function driveState(d: Drive): DriveState {
  if (d.current === null) return "unknown";
  const there = d.current >= d.target;
  if (there && d.canFall && !d.final) return "past";
  if (d.side === "over") return there ? "reached" : d.final ? "short" : "running";
  return there ? "broken" : d.final ? "held" : "running";
}

/** Where the pick stands: "3rd and 118" for an over, "3rd, 1 catch to give" for an under. */
export function downAndDistance(d: Drive): string {
  const at = d.current ?? 0;
  switch (driveState(d)) {
    case "unknown":
      return "No number yet";
    case "past": {
      const by = at - d.target;
      return `${DOWNS[d.down]}, ${by} ${by === 1 ? d.unit[0] : d.unit[1]} past it`;
    }
    case "reached":
      return `Reached, ${at}`;
    case "short":
      return `Stopped ${d.target - at} short`;
    case "broken":
      return `Broken at ${at}`;
    case "held":
      return `Held to ${at}`;
    case "running": {
      if (d.side === "over") return `${DOWNS[d.down]} and ${d.target - at}`;
      const left = d.target - 1 - at;
      return `${DOWNS[d.down]}, ${left} ${left === 1 ? d.unit[0] : d.unit[1]} to give`;
    }
  }
}

/** A number's place on the field, in percent of the way to the target, kept between the goal lines. */
export function drivePosition(value: number, target: number): number {
  if (!(target > 0)) throw new Error("drivePosition: target must be above 0");
  return Math.min(Math.max((value / target) * 100, 0), 100);
}
