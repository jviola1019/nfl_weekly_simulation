import { type PricedQuote, rulerPosition } from "@/lib/odds";
import { signedPct } from "@/lib/format";

/**
 * One bet at every book, on one scale. The white line is a fair price; a tick left of it costs money
 * on average and a tick right of it returns some. Gold is the best price among the reader's books,
 * and faded ticks are books switched off. Lines differ between books, so the scale is value and not
 * payout: a book with a worse payout on an easier line can still be the gold tick.
 */
export function PriceRuler({ label, prices, best, venues }: { label: string; prices: readonly PricedQuote[]; best: PricedQuote | null; venues?: ReadonlySet<string> }) {
  const books = new Set(prices.map((p) => p.venueId)).size;
  const summary = `${label}. ${books} ${books === 1 ? "book" : "books"}. ${best ? `The best is ${signedPct(best.value, 1)} against a fair price.` : "None of your books quotes it."}`;
  const fair = rulerPosition(0);
  return (
    <div role="img" aria-label={summary} data-ruler className="relative h-9 overflow-hidden rounded-field border border-turf-edge" style={{ background: "var(--turf-b)" }}>
      <span className="absolute inset-y-0 right-0" style={{ left: `${fair}%`, background: "var(--turf-a)" }} />
      <span className="field-marker absolute inset-y-0 w-0.5 -translate-x-1/2" style={{ left: `${fair}%`, background: "var(--turf-line-mid)" }} />
      {prices.map((p) =>
        p === best ? null : (
          <span
            key={`${p.venueId}|${p.line}`}
            data-tick
            className={`field-marker absolute inset-y-2.5 w-1 -translate-x-1/2 ${venues && !venues.has(p.venueId) ? "opacity-30" : ""}`}
            style={{ left: `${rulerPosition(p.value)}%`, background: "var(--turf-number)" }}
          />
        )
      )}
      {best ? (
        <span data-tick="best" className="field-marker absolute inset-y-1 w-1.5 -translate-x-1/2" style={{ left: `${rulerPosition(best.value)}%`, background: "var(--field-model)", boxShadow: "0 0 0 1px var(--field-outline)" }} />
      ) : null}
    </div>
  );
}
