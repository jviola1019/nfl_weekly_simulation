import Link from "next/link";
import { redirect } from "next/navigation";
import { DeskTabs } from "@/components/DeskTabs";
import { PriceRuler } from "@/components/PriceRuler";
import { StatusBadge } from "@/components/StatusBadge";
import { Card, chipClass, DataTable, Page, PageHeader, QUIET_BUTTON_CLASS, Section, Stamp } from "@/components/ui";
import { requireUser } from "@/lib/auth/requireUser";
import { noRunContext, runContext } from "@/lib/context";
import { deskProps, publicSlate, venueNames } from "@/lib/data/queries";
import { betLabel, marketLabel, type PropMarket } from "@/lib/deskProps";
import { pct, signedPct } from "@/lib/format";
import { bestPrice, bookReport, fairAmerican, type PricedQuote } from "@/lib/odds";

export const dynamic = "force-dynamic";
export const metadata = { title: "Prices", description: "The private desk: every book's price for a bet beside a fair one.", robots: { index: false } };

const american = (a: number | null) => (a === null ? "–" : a > 0 ? `+${a}` : `−${Math.abs(a)}`);
const BEST_ROWS = 10;
/** Below this chance a value rests on a few simulated games, so the best-value list leaves it out. */
const MIN_CHANCE = 0.2;

interface Side {
  market: PropMarket;
  label: string;
  prices: PricedQuote[];
  best: PricedQuote | null;
}

/** Each side of each market that has a price, with the best one among the chosen books. */
function sides(markets: readonly PropMarket[], venues: ReadonlySet<string>): Side[] {
  return markets.flatMap((market) =>
    [...new Set(market.prices.map((p) => p.side))].map((side) => {
      const prices = market.prices.filter((p) => p.side === side);
      const best = bestPrice(prices, venues);
      return { market, prices, best, label: `${market.fullName} ${betLabel(market.marketId, side, (best ?? prices[0]!).line)}` };
    })
  );
}

/** The better side of each player's market, best value first. */
function betterSides(rows: readonly Side[]): Side[] {
  const kept = new Map<string, Side>();
  for (const r of rows) {
    const key = `${r.market.playerId}|${r.market.marketId}`;
    const held = kept.get(key);
    if (!held || (r.best?.value ?? -Infinity) > (held.best?.value ?? -Infinity)) kept.set(key, r);
  }
  return [...kept.values()].sort((a, b) => (b.best?.value ?? -Infinity) - (a.best?.value ?? -Infinity));
}

function PriceRow({ row, venues, names }: { row: Side; venues: ReadonlySet<string>; names: Record<string, string> }) {
  const { best } = row;
  return (
    <li className="flex flex-col gap-snug border-t border-rule py-control first:border-t-0 first:pt-0 last:pb-0">
      <div className="flex items-baseline justify-between gap-control">
        <span className="font-semibold">{row.label}</span>
        <span data-value className={`num wdth-expanded text-xl font-extrabold ${best && best.value > 0 ? "text-good" : ""}`}>{best ? signedPct(best.value, 1) : "–"}</span>
      </div>
      <PriceRuler label={row.label} prices={row.prices} best={best} venues={venues} />
      <div className="num flex flex-wrap justify-between gap-x-control text-sm">
        <span className="font-semibold">{best ? `${names[best.venueId] ?? best.venueId} ${american(best.priceAmerican)}` : "None of your books quotes it"}</span>
        {best ? <span className="text-muted">{`${pct(best.win)} chance, fair at ${american(fairAmerican(best.win / (1 - best.push)))}`}</span> : null}
      </div>
    </li>
  );
}

export default async function PricesPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const user = await requireUser();
  if (!user) redirect("/login");
  const { run, games } = await publicSlate();
  const markets = run ? await deskProps(run.runId) : [];
  const names = await venueNames();
  const quoted = markets.filter((m) => m.prices.length > 0);
  const books = [...new Set(quoted.flatMap((m) => m.prices.map((p) => p.venueId)))].sort();
  const query = await searchParams;
  const asked = [query.book ?? []].flat().filter((b) => books.includes(b));
  const venues = new Set(asked.length ? asked : books);
  const rows = sides(quoted, venues);
  const top = rows
    .filter((r) => r.best && r.best.win >= MIN_CHANCE)
    .sort((a, b) => b.best!.value - a.best!.value)
    .slice(0, BEST_ROWS);
  const playable = games.filter((g) => quoted.some((m) => m.gameId === g.gameId));
  const game = playable.find((g) => g.gameId === [query.game ?? []].flat()[0]) ?? playable[0] ?? null;
  const gameRows = betterSides(rows.filter((r) => r.market.gameId === game?.gameId));
  const gameHref = (gameId: string) => `/desk/prices?${new URLSearchParams([["game", gameId], ...asked.map((b) => ["book", b])]).toString()}#game-prices`;
  const report = bookReport(quoted.map((m) => m.prices));
  const newest = quoted.reduce<string | null>((a, m) => (m.capturedAt && (!a || m.capturedAt > a) ? m.capturedAt : a), null);
  const unpriced = markets.reduce((n, m) => n + m.unpriced, 0);

  return (
    <Page>
      <PageHeader
        title="Prices"
        lead={
          <span className="flex flex-wrap items-center gap-snug">
            <StatusBadge status="unvalidated" label="Props model unvalidated" />
            <span>What each book charges for the same bet, beside a fair price. Value holds only if our chance is right.</span>
          </span>
        }
        context={run ? runContext(run) : noRunContext("nothing has been ingested")}
      />
      <DeskTabs current="/desk/prices" />

      {quoted.length === 0 ? (
        <Section id="no-prices" title="No prices in this run">
          <p data-desk="no-prices" className="max-w-measure">
            {markets.length === 0
              ? "This run carries no player props. Run run_week.R with player props switched on, then ingest its bundle."
              : "This run has player projections and saw no sportsbook price. Prices are left out of bundles written in CI, because those are public; a run on your own machine carries the ones it captured."}
          </p>
        </Section>
      ) : (
        <>
          <Section id="books" title="Your books">
            <form method="get" className="flex flex-wrap items-center gap-snug">
              {game ? <input type="hidden" name="game" value={game.gameId} /> : null}
              {books.map((b) => (
                <label key={b} className="inline-flex h-11 items-center gap-snug rounded-control border border-rule px-control text-sm">
                  <input type="checkbox" name="book" value={b} defaultChecked={venues.has(b)} />
                  {names[b] ?? b}
                </label>
              ))}
              <button type="submit" className={QUIET_BUTTON_CLASS}>Compare these</button>
            </form>
            <p className="max-w-measure text-sm text-muted">
              Newest price: <Stamp iso={newest} />. Gold is the best of your books, the white line is a fair price.
              {unpriced > 0 ? ` ${unpriced} ${unpriced === 1 ? "quote has" : "quotes have"} no chance at ${unpriced === 1 ? "its" : "their"} line and ${unpriced === 1 ? "is" : "are"} left out.` : ""}
            </p>
          </Section>

          <Section id="best" title={top.some((r) => r.best!.value > 0) ? "Closest to fair, or better" : "Closest to fair"}>
            <Card>
              <ol data-desk="best-prices" className="flex flex-col">
                {top.map((r) => <PriceRow key={`${r.market.gameId}|${r.label}`} row={r} venues={venues} names={names} />)}
              </ol>
            </Card>
          </Section>

          {game ? (
            <Section id="game-prices" title={`${game.awayName} at ${game.homeName}`}>
              <nav aria-label="Games" className="flex flex-wrap gap-snug">
                {playable.map((g) => (
                  <Link key={g.gameId} href={gameHref(g.gameId)} aria-current={g.gameId === game.gameId ? "true" : undefined} className={chipClass(g.gameId === game.gameId)}>
                    {`${g.awayTeamId} at ${g.homeTeamId}`}
                  </Link>
                ))}
              </nav>
              <p className="max-w-measure text-sm text-muted">The better side of each player&apos;s line. Open a market to read it.</p>
              <div data-desk="game-prices" className="flex flex-col gap-snug">
                {[...new Set(gameRows.map((r) => r.market.marketId))].map((m, i) => {
                  const own = gameRows.filter((r) => r.market.marketId === m);
                  return (
                    <Card key={m} pad="none">
                      <details open={i === 0}>
                        <summary className="flex min-h-11 cursor-pointer items-center justify-between gap-control px-4">
                          <span className="font-semibold first-letter:capitalize">{marketLabel(m)}</span>
                          <span className="num text-sm text-muted">{`${own.length} ${own.length === 1 ? "player" : "players"}, best ${own[0]!.best ? signedPct(own[0]!.best.value, 1) : "–"}`}</span>
                        </summary>
                        <ul className="flex flex-col px-4 pb-4">
                          {own.map((r) => <PriceRow key={r.label} row={r} venues={venues} names={names} />)}
                        </ul>
                      </details>
                    </Card>
                  );
                })}
              </div>
            </Section>
          ) : null}

          <Section id="report" title="Which book costs least">
            <Card>
              <DataTable
                data-desk="book-report"
                caption="What a 100 dollar bet loses on average at each book, over the bets it quotes here"
                numeric
                minWidth="table"
                columns={[
                  { key: "book", header: "Book", rowHeader: true, nowrap: true },
                  { key: "cost", header: "Cost of a $100 bet", nowrap: true },
                  { key: "best", header: "Best price", nowrap: true },
                  { key: "bets", header: "Bets quoted", nowrap: true }
                ]}
                empty="Fewer than two books quote the same bet."
                rows={report.map((r) => ({
                  key: r.venueId,
                  cells: { book: names[r.venueId] ?? r.venueId, cost: `$${(100 * r.cost).toFixed(2)}`, best: pct(r.best / r.bets), bets: r.bets }
                }))}
              />
            </Card>
            <p className="max-w-measure text-sm text-muted">Books quote different bets, so compare costs only roughly. Checking two or three books saves more than keeping to one.</p>
          </Section>
        </>
      )}
    </Page>
  );
}
