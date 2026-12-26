import { endSpot, lineToGain, type Play, type SimDrive, spot } from "@/lib/simGames";
import { teamColors } from "@/lib/teams";

/**
 * One possession on the flat field: every snap so far is a bar on its own row, from where the ball
 * was to where it went, oldest at the top. Blue is the line of scrimmage and gold the first-down line,
 * as on a broadcast. The away team moves right. The sentence under the field says the same in words.
 */
const ZONE = 9;
const ROW = 5;
const YARDS = [10, 20, 30, 40, 50, 60, 70, 80, 90];

export function FlatField({ plays, drive, at, awayId, homeId, label }: { plays: readonly Play[]; drive: SimDrive; at: number; awayId: string; homeId: string; label: string }) {
  const shown = plays.slice(drive.first, at + 1);
  const rows = Math.max(8, drive.count);
  const height = rows * ROW + 6;
  const now = plays[at]!;
  const gain = lineToGain(now);
  const away = teamColors(awayId);
  const home = teamColors(homeId);
  const y = (i: number) => 4 + i * ROW + ROW / 2;
  return (
    <svg data-replay="field" role="img" aria-label={label} viewBox={`${-ZONE} 0 ${100 + 2 * ZONE} ${height}`} className="block w-full rounded-field">
      <rect x={-ZONE} width={100 + 2 * ZONE} height={height} fill="var(--turf-a)" />
      {[10, 30, 50, 70, 90].map((x) => (
        <rect key={x} x={x} width={10} height={height} fill="var(--turf-b)" />
      ))}
      {YARDS.map((x) => (
        <g key={x}>
          <line x1={x} x2={x} y1={0} y2={height} stroke={x === 50 ? "var(--turf-line-mid)" : "var(--turf-line)"} strokeWidth={0.3} />
          <text x={x} y={height - 1.2} textAnchor="middle" fontSize={3.4} fontWeight={700} fill="var(--turf-number)">
            {x <= 50 ? x : 100 - x}
          </text>
        </g>
      ))}
      {[{ id: awayId, c: away, x: -ZONE, turn: -90 }, { id: homeId, c: home, x: 100, turn: 90 }].map((z) => (
        <g key={z.id}>
          <rect x={z.x} width={ZONE} height={height} fill={z.c.primary} />
          <text transform={`translate(${z.x + ZONE / 2} ${height / 2}) rotate(${z.turn})`} textAnchor="middle" dominantBaseline="central" fontSize={6} fontWeight={800} fill={z.c.ink}>
            {z.id}
          </text>
        </g>
      ))}
      <line data-mark="scrimmage" x1={spot(now)} x2={spot(now)} y1={0} y2={height} stroke="var(--field-market)" strokeWidth={0.7} />
      {gain > 0 && gain < 100 ? <line data-mark="first-down" x1={gain} x2={gain} y1={0} y2={height} stroke="var(--field-model)" strokeWidth={0.7} /> : null}
      {shown.map((p, i) => {
        const current = drive.first + i === at;
        const a = spot(p);
        const b = endSpot(p);
        const flat = Math.abs(a - b) < 0.5;
        return (
          <g key={i} data-snap={current ? "now" : "past"} opacity={current ? 1 : 0.55}>
            {flat ? null : (
              <line x1={a} x2={b} y1={y(i)} y2={y(i)} stroke="var(--turf-line-mid)" strokeWidth={current ? 2 : 1.4} strokeDasharray={p.kind === "pass" ? "2.2 1.1" : undefined} />
            )}
            <ellipse cx={b} cy={y(i)} rx={current ? 1.9 : 1.1} ry={current ? 1.3 : 0.8} fill={current ? "var(--field-actual)" : "var(--turf-line-mid)"} stroke="var(--field-outline)" strokeWidth={0.3} className={current ? "replay-ball" : undefined} style={current ? ({ "--from": `${a - b}px` } as React.CSSProperties) : undefined} />
          </g>
        );
      })}
    </svg>
  );
}
