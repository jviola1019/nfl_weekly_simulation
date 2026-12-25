import { type SampleStat, type SimSample, statOf } from "@/lib/simSamples";

const ROWS = 10;
const CELL = 10;

/**
 * Every kept simulation as one square, highest first from the left, so the blue share of the wall is
 * the chance of going over. A square opens its game. The wall is a picture for a pointer: the links
 * inside it are out of the tab order and hidden from assistive technology, and the page's previous
 * and next links walk the same order by keyboard.
 */
export function SampleWall({ order, by, line, current, href, label }: {
  order: readonly SimSample[];
  by: SampleStat;
  line: number;
  current: number;
  href: (simNo: number) => string;
  label: string;
}) {
  const columns = Math.ceil(order.length / ROWS);
  return (
    <figure className="flex flex-col gap-snug">
      <figcaption className="sr-only">{label}</figcaption>
      <svg aria-hidden="true" data-wall viewBox={`0 0 ${columns * CELL} ${ROWS * CELL}`} className="block w-full rounded-field border border-turf-edge" style={{ background: "var(--turf-b)" }}>
        {order.map((s, i) => {
          const value = statOf(s, by);
          const over = value !== null && value > line;
          const here = s.simNo === current;
          return (
            <a key={s.simNo} href={href(s.simNo)} tabIndex={-1}>
              <rect
                data-over={over}
                x={Math.floor(i / ROWS) * CELL + (here ? 1.5 : 0.5)}
                y={(i % ROWS) * CELL + (here ? 1.5 : 0.5)}
                width={here ? CELL - 3 : CELL - 1}
                height={here ? CELL - 3 : CELL - 1}
                fill={over ? "var(--field-market)" : "var(--turf-a)"}
                stroke={here ? "var(--field-actual)" : "none"}
                strokeWidth={here ? 1.5 : 0}
              />
            </a>
          );
        })}
      </svg>
    </figure>
  );
}
