import { type Drive, downAndDistance, drivePosition, driveState } from "@/lib/drive";
import { pct } from "@/lib/format";
import { teamColors } from "@/lib/teams";

/**
 * One pick as a drive on the night-turf field (the field of components/Field.tsx, with the same
 * tokens). The left end zone is the player's team; the right one carries the number that decides
 * the pick. Rose is where it stands, gold is the number that makes it an even chance by the next
 * break, blue is the projected finish. Every value is also text, so nothing depends on colour.
 */
export interface DriveStripProps {
  label: string;
  teamId: string;
  opponentId: string;
  drive: Drive;
  /** The chance it wins from here; null when there is none to show. */
  chance: number | null;
  /** The number that makes it an even chance by the next break, e.g. { value: 129, by: "halftime" }. */
  even?: { value: number; by: string } | null;
  projected?: number | null;
}

const RESULT = { reached: "Hit", held: "Hit", short: "Missed", broken: "Missed" } as const;

export function DriveStrip({ label, teamId, opponentId, drive, chance, even = null, projected = null }: DriveStripProps) {
  const team = teamColors(teamId);
  const opponent = teamColors(opponentId);
  const state = driveState(drive);
  const result = state === "running" || state === "past" || state === "unknown" ? null : RESULT[state];
  const where = downAndDistance(drive);
  const mark = result ? null : even;
  const summary = [
    `${label}. ${where}.`,
    drive.current === null ? "" : `Now ${drive.current}.`,
    mark ? `Even at ${mark.value} by ${mark.by}.` : "",
    projected === null ? "" : `Projected ${projected}.`
  ]
    .filter(Boolean)
    .join(" ");
  const markers = [
    projected === null ? null : { key: "projected", at: projected, color: "var(--field-market)" },
    mark ? { key: "even", at: mark.value, color: "var(--field-model)" } : null
  ].filter((m) => m !== null);

  return (
    <div data-drive={state} className="flex flex-col gap-snug">
      <div className="flex items-baseline justify-between gap-control">
        <span className="font-semibold">{label}</span>
        <span className={`num wdth-expanded text-xl font-extrabold ${result === "Hit" ? "text-good" : ""}`}>{result ?? (chance === null ? "–" : pct(chance))}</span>
      </div>
      <div role="img" aria-label={summary} className="flex h-12 overflow-hidden rounded-field border border-turf-edge">
        <span className="wdth-expanded flex w-10 shrink-0 items-center justify-center text-sm font-extrabold tracking-code" style={{ background: team.primary, color: team.ink }}>
          <span style={{ writingMode: "vertical-rl", transform: "rotate(180deg)" }}>{teamId}</span>
        </span>
        <span className="relative flex-1" style={{ backgroundImage: "var(--turf-stripes)", backgroundSize: "100% 100%" }}>
          {markers.map((m) => (
            <span
              key={m.key}
              data-marker={m.key}
              className="field-marker absolute -top-px -bottom-px w-1.25 -translate-x-1/2"
              style={{ left: `${drivePosition(m.at, drive.target)}%`, background: m.color, boxShadow: "0 0 0 1px var(--field-outline)" }}
            />
          ))}
          {drive.current === null ? null : (
            <span
              data-marker="now"
              className="field-marker absolute top-2.5 bottom-2.5 w-4 -translate-x-1/2 rounded-full border-2"
              style={{ left: `${drivePosition(drive.current, drive.target)}%`, background: "var(--field-actual)", borderColor: "var(--turf-line-mid)" }}
            />
          )}
        </span>
        <span className="num wdth-expanded flex w-14 shrink-0 items-center justify-center text-base font-extrabold" style={{ background: opponent.primary, color: opponent.ink }}>
          {drive.side === "under" ? drive.target - 0.5 : drive.target}
        </span>
      </div>
      <div className="num flex justify-between gap-control text-sm">
        <span className="font-semibold">{where}</span>
        {mark ? (
          <span className="text-muted">
            Even at {mark.value} by {mark.by}
          </span>
        ) : null}
      </div>
    </div>
  );
}
