/**
 * Score fit: the reader shades the final scores they expect, and this finds the listed bets that
 * pay on most nearly the same scores (design: docs/superpowers/specs/2026-12-25-drives-and-score-fit-design.md).
 * It compares sets of final scores. It does not re-price one bet given another.
 */
export interface ScoreGrid {
  /** Points run from 0 to size - 1 for each team; the last row and column hold everything above. */
  size: number;
  /** The share of simulated games ending in each score, row by row: p[home * size + away]. */
  p: ArrayLike<number>;
}

export interface ScoreBet {
  id: string;
  covers: (away: number, home: number) => boolean;
}

export interface Fit {
  bet: ScoreBet;
  /** How often the bet wins. */
  win: number;
  /** Overlap over union of the shaded scores and the bet's winning scores, by chance: 1 is the same set. */
  match: number;
  /** The share of the shaded chance on which the bet loses. */
  missed: number;
  /** The share of the bet's wins that fall outside the shading. */
  outside: number;
}

function check(grid: ScoreGrid): void {
  const cells = grid.size * grid.size;
  if (grid.p.length !== cells) throw new Error(`score grid: expected ${cells} cells, got ${grid.p.length}`);
  let sum = 0;
  for (let i = 0; i < cells; i++) sum += grid.p[i]!;
  if (Math.abs(sum - 1) > 1e-3) throw new Error(`score grid: shares add to ${sum.toFixed(3)}`);
}

/** The chance that the final score lands in the shading. */
export function paintedShare(grid: ScoreGrid, painted: Uint8Array): number {
  check(grid);
  let share = 0;
  for (let i = 0; i < painted.length; i++) if (painted[i]) share += grid.p[i]!;
  return share;
}

export function fitBet(grid: ScoreGrid, painted: Uint8Array, bet: ScoreBet): Fit {
  const shaded = paintedShare(grid, painted);
  let win = 0;
  let both = 0;
  for (let home = 0; home < grid.size; home++) {
    for (let away = 0; away < grid.size; away++) {
      if (!bet.covers(away, home)) continue;
      const i = home * grid.size + away;
      win += grid.p[i]!;
      if (painted[i]) both += grid.p[i]!;
    }
  }
  const union = shaded + win - both;
  return { bet, win, match: union > 0 ? both / union : 0, missed: shaded > 0 ? 1 - both / shaded : 0, outside: win > 0 ? 1 - both / win : 0 };
}

/** The chance of the scores on which exactly one of two bets pays. */
function difference(grid: ScoreGrid, a: ScoreBet, b: ScoreBet): number {
  let d = 0;
  for (let home = 0; home < grid.size; home++)
    for (let away = 0; away < grid.size; away++) if (a.covers(away, home) !== b.covers(away, home)) d += grid.p[home * grid.size + away]!;
  return d;
}

/** The closest bets, best first, skipping one that pays on nearly the same scores as a better match. */
export function bestFits(grid: ScoreGrid, painted: Uint8Array, bets: ScoreBet[], { limit = 3, distinct = 0.05 } = {}): Fit[] {
  if (paintedShare(grid, painted) === 0) return [];
  const ranked = bets.map((bet) => fitBet(grid, painted, bet)).sort((a, b) => b.match - a.match);
  const out: Fit[] = [];
  for (const f of ranked) {
    if (out.length === limit) break;
    if (f.match > 0 && out.every((o) => difference(grid, o.bet, f.bet) >= distinct)) out.push(f);
  }
  return out;
}
