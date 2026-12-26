/**
 * A simulated game, snap by snap (bundle table sim_games, written by R/play_bundle.R). Every snap is
 * a whole real snap drawn by the play engine; the player on it is assigned by share, so these are
 * illustrations of a simulation, not reports of anything that happened.
 */
export const PLAY_CLASSES = ["run", "pass", "punt", "field_goal", "kneel", "spike", "penalty"] as const;
export const PLAY_OUTCOMES = ["on", "touchdown", "field_goal", "missed_field_goal", "punt", "turnover", "downs", "defense_touchdown", "safety", "half_over"] as const;

export interface Play {
  quarter: number;
  seconds: number;
  ball: "away" | "home";
  down: number;
  distance: number;
  /** Yards to the end zone the offense is attacking. */
  toGoal: number;
  kind: (typeof PLAY_CLASSES)[number];
  yards: number;
  outcome: (typeof PLAY_OUTCOMES)[number];
  player: string | null;
  passer: string | null;
  complete: boolean;
  sack: boolean;
  away: number;
  home: number;
}

export interface SimGame {
  simNo: number;
  awayScore: number;
  homeScore: number;
  plays: Play[];
}

/** Where the ball is, 0 at the away team's goal line (left) to 100 at the home team's (right). The away team moves right. */
export const spot = (p: Play): number => (p.ball === "away" ? 100 - p.toGoal : p.toGoal);
export const endSpot = (p: Play): number => Math.min(100, Math.max(0, spot(p) + (p.ball === "away" ? p.yards : -p.yards)));
/** The first-down line on the same scale. */
export const lineToGain = (p: Play): number => (p.ball === "away" ? spot(p) + p.distance : spot(p) - p.distance);

export interface SimDrive {
  ball: "away" | "home";
  from: number;
  /** Index of the drive's first play in the game, and how many it has. */
  first: number;
  count: number;
  yards: number;
  outcome: Play["outcome"];
}

export function drives(plays: readonly Play[]): SimDrive[] {
  const out: SimDrive[] = [];
  let first = 0;
  plays.forEach((p, i) => {
    const next = plays[i + 1];
    const half = (q: number) => (q <= 2 ? 1 : q <= 4 ? 2 : 3);
    if (p.outcome === "on" && next && next.ball === p.ball && half(next.quarter) === half(p.quarter)) return;
    const own = plays.slice(first, i + 1);
    out.push({
      ball: p.ball, from: spot(own[0]!), first, count: own.length, outcome: p.outcome === "on" ? "half_over" : p.outcome,
      yards: own.reduce((sum, x) => sum + (x.kind === "run" || x.kind === "pass" ? x.yards : 0), 0)
    });
    first = i + 1;
  });
  return out;
}

export const DRIVE_RESULT: Record<Play["outcome"], string> = {
  on: "Still going", touchdown: "Touchdown", field_goal: "Field goal", missed_field_goal: "Missed field goal", punt: "Punt", turnover: "Turnover",
  downs: "Stopped on downs", defense_touchdown: "Returned for a touchdown", safety: "Safety", half_over: "End of half"
};

const ORDINAL = ["", "1st", "2nd", "3rd", "4th"];
const yardsText = (n: number) => (n === 0 ? "no gain" : n < 0 ? `a loss of ${-n}` : `${n} ${n === 1 ? "yard" : "yards"}`);

export function clockText(p: Pick<Play, "quarter" | "seconds">): string {
  const time = `${Math.floor(p.seconds / 60)}:${String(p.seconds % 60).padStart(2, "0")}`;
  return p.quarter > 4 ? `Overtime ${time}` : `Q${p.quarter} ${time}`;
}

/** "3rd and 4 at SEA 37": the side of the field is the team whose goal line is nearer. */
export function situation(p: Play, awayId: string, homeId: string): string {
  const [offense, defense] = p.ball === "away" ? [awayId, homeId] : [homeId, awayId];
  const where = p.toGoal === 50 ? "midfield" : p.toGoal > 50 ? `${offense} ${100 - p.toGoal}` : `${defense} ${p.toGoal}`;
  return `${ORDINAL[p.down]} and ${p.distance >= p.toGoal ? "goal" : p.distance} at ${where}`;
}

/** One plain sentence for a snap. An unnamed player is "a teammate": the engine leaves some work to players it cannot name. */
export function describePlay(p: Play, name: (id: string) => string): string {
  const who = p.player === null ? "a teammate" : name(p.player);
  const Who = p.player === null ? "A teammate" : who;
  const passer = p.passer === null ? "The quarterback" : name(p.passer);
  const tail =
    p.outcome === "touchdown" ? ", touchdown" : p.outcome === "downs" ? ", stopped on downs" : p.outcome === "safety" ? ", safety"
    : p.outcome === "defense_touchdown" ? ", returned for a touchdown" : p.outcome === "turnover" && !(p.kind === "pass" && !p.complete && !p.sack) ? ", fumble lost" : "";
  switch (p.kind) {
    case "run":
      return `${Who} runs for ${yardsText(p.yards)}${tail}.`;
    case "pass":
      if (p.sack) return `${passer} is sacked for ${yardsText(p.yards)}${tail}.`;
      if (p.complete) return `${passer} to ${who} for ${yardsText(p.yards)}${tail}.`;
      if (p.outcome === "turnover") return `${passer} is intercepted.`;
      if (p.outcome === "defense_touchdown") return `${passer} is intercepted, returned for a touchdown.`;
      return `${passer} throws incomplete${p.player === null ? "" : ` to ${who}`}${tail}.`;
    case "punt":
      return p.outcome === "defense_touchdown" ? "Punt, returned for a touchdown." : "Punt.";
    case "field_goal":
      return `Field goal from ${p.toGoal + 18} yards ${p.outcome === "field_goal" ? "is good" : "misses"}.`;
    case "kneel":
      return "The quarterback kneels.";
    case "spike":
      return "The quarterback spikes the ball.";
    case "penalty":
      return "Penalty before the snap counts.";
  }
}
