import Link from "next/link";
import { redirect } from "next/navigation";
import { DeskTabs } from "@/components/DeskTabs";
import { SampleWall } from "@/components/SampleWall";
import { StatusBadge } from "@/components/StatusBadge";
import { Card, chipClass, DataTable, Grid, INPUT_CLASS, Page, PageHeader, QUIET_BUTTON_CLASS, Section } from "@/components/ui";
import { requireUser } from "@/lib/auth/requireUser";
import { noRunContext, runContext } from "@/lib/context";
import { deskProps, deskSamples, keptGames, publicSlate } from "@/lib/data/queries";
import { marketLabel } from "@/lib/deskProps";
import { pct } from "@/lib/format";
import { type BoxCell, boxScore, neighbours, type SamplePlayer, type SampleStat, shareOver, sortSamples } from "@/lib/simSamples";

export const dynamic = "force-dynamic";
export const metadata = { title: "Simulations", description: "The private desk: whole simulated games, with every player's numbers against his line.", robots: { index: false } };

const MARKETS = ["passing_yards", "rushing_yards", "receptions", "receiving_yards", "anytime_td"] as const;
const HEADERS: Record<(typeof MARKETS)[number], string> = {
  passing_yards: "Pass yds", rushing_yards: "Rush yds", receptions: "Catches", receiving_yards: "Rec yds", anytime_td: "TD"
};

interface Choice {
  id: string;
  label: string;
  by: SampleStat;
  line: number;
}

function Cell({ cell }: { cell: BoxCell | undefined }) {
  if (!cell) return <span className="text-muted">–</span>;
  return (
    <span data-over={cell.over ?? undefined} className="inline-flex flex-col">
      <span className={cell.over ? "font-extrabold text-market" : ""}>{cell.value}</span>
      <span className="text-xs text-muted">{cell.line === null ? "no line" : `${cell.over ? "over" : "under"} ${cell.line}`}</span>
    </span>
  );
}

export default async function SimsPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const user = await requireUser();
  if (!user) redirect("/login");
  const query = await searchParams;
  const one = (key: string) => [query[key] ?? []].flat()[0];
  const { run, games } = await publicSlate();
  const markets = run ? await deskProps(run.runId) : [];
  const playable = games.filter((g) => markets.some((m) => m.gameId === g.gameId));
  const game = playable.find((g) => g.gameId === one("game")) ?? playable[0] ?? null;
  const [samples, kept] = run && game
    ? await Promise.all([deskSamples(run.runId, game.gameId), keptGames(run.runId, game.gameId)])
    : [[], { games: 0, boxes: false }];
  const own = markets.filter((m) => m.gameId === game?.gameId);

  const players = new Map<string, SamplePlayer>();
  for (const m of own) {
    const p = players.get(m.playerId) ?? { playerId: m.playerId, fullName: m.fullName, teamId: m.teamId, lines: {} };
    if (m.line !== null) p.lines[m.marketId] = m.line;
    players.set(m.playerId, p);
  }
  const choices: Choice[] = game
    ? [
        { id: "margin", label: `${game.homeName} win`, by: { kind: "margin" }, line: 0 },
        ...own
          .filter((m) => m.line !== null)
          .map((m) => ({
            id: `${m.playerId}:${m.marketId}`,
            label: m.marketId === "anytime_td" ? `${m.fullName} ${marketLabel(m.marketId)}` : `${m.fullName} over ${m.line} ${marketLabel(m.marketId)}`,
            by: { kind: "player" as const, playerId: m.playerId, marketId: m.marketId },
            line: m.line!
          }))
      ]
    : [];
  const choice = choices.find((c) => c.id === one("by")) ?? choices[0] ?? null;
  const order = choice ? sortSamples(samples, choice.by) : [];
  const picked = order.find((s) => String(s.simNo) === one("sim")) ?? order[Math.floor(order.length / 2)] ?? null;
  const href = (o: { game?: string; by?: string; sim?: number }) => {
    const p = new URLSearchParams();
    p.set("game", o.game ?? game?.gameId ?? "");
    if (!o.game) p.set("by", o.by ?? choice?.id ?? "margin");
    if (o.sim !== undefined) p.set("sim", String(o.sim));
    return `/desk/sims?${p.toString()}`;
  };

  return (
    <Page>
      <PageHeader
        title="Simulations"
        lead={
          <span className="flex flex-wrap items-center gap-snug">
            <StatusBadge status="unvalidated" label="Props model unvalidated" />
            <span>Whole games from the simulator. Open one to read every player&apos;s numbers against his line.</span>
          </span>
        }
        context={run ? runContext(run) : noRunContext("nothing has been ingested")}
      />
      <DeskTabs current="/desk/sims" />

      {!game || !choice || !picked ? (
        <Section id="no-sims" title="No simulated games in this run">
          <p data-desk="no-sims" className="max-w-measure">This run kept no whole games. A run of run_week.R with player props switched on keeps 400 for each game.</p>
        </Section>
      ) : (
        (() => {
          const share = shareOver(order, choice.by, choice.line);
          const near = neighbours(order, picked.simNo);
          const box = boxScore(picked, [...players.values()]);
          return (
            <>
              <nav aria-label="Games" className="flex flex-wrap gap-snug">
                {playable.map((g) => (
                  <Link key={g.gameId} href={href({ game: g.gameId })} aria-current={g.gameId === game.gameId ? "true" : undefined} className={chipClass(g.gameId === game.gameId)}>
                    {`${g.awayTeamId} at ${g.homeTeamId}`}
                  </Link>
                ))}
              </nav>

              <Section id="wall" title={`${share.n} simulated games`}>
                <form method="get" className="flex flex-wrap items-end gap-control">
                  <input type="hidden" name="game" value={game.gameId} />
                  <label className="min-w-0 flex-1 text-sm">
                    Sort by
                    <select name="by" defaultValue={choice.id} key={`${game.gameId}|${choice.id}`} className={INPUT_CLASS}>
                      {choices.map((c) => <option key={c.id} value={c.id}>{c.label}</option>)}
                    </select>
                  </label>
                  <button type="submit" className={QUIET_BUTTON_CLASS}>Sort</button>
                </form>
                <SampleWall order={order} by={choice.by} line={choice.line} current={picked.simNo} href={(sim) => href({ sim })} label={`${choice.label}, ${pct(share.over)} of ${share.n} kept simulations`} />
                <p data-desk="share" className="num max-w-measure">
                  <strong>{pct(share.over)}</strong> {choice.label}. Each square is one game; blue squares are the ones where it happened.
                  {` With ${share.n} games kept, this share can sit ${Math.ceil(100 * 1.96 * Math.sqrt(0.25 / share.n))} points from the full run's.`}
                </p>
                <div className="flex flex-wrap gap-snug">
                  {near?.previous ? <Link href={href({ sim: near.previous })} className={QUIET_BUTTON_CLASS}>Previous game</Link> : null}
                  {near?.next ? <Link href={href({ sim: near.next })} className={QUIET_BUTTON_CLASS}>Next game</Link> : null}
                </div>
              </Section>

              <Section id="game" title={<span data-desk="score">{`${game.awayName} ${picked.awayScore}, ${game.homeName} ${picked.homeScore}`}</span>}>
                <p className="num max-w-measure text-sm text-muted">
                  {`Simulation ${picked.simNo}. ${box.overs} of ${box.lines} player lines went over. Numbers in blue are over. ${kept.boxes ? "Every number comes from the same simulated plays. Players without a projection are not listed." : "Each player is drawn with the game's total and not with his teammates, so a team's receiving yards need not add up to its passing yards."}`}
                  {kept.games ? <>{" "}<Link href={`/games/${game.gameId}/sim`}>Watch whole games play by play</Link>.</> : null}
                </p>
                {kept.boxes ? <StatusBadge status="failed" label="These games come from the play engine. That engine failed its tests." /> : null}
                <Grid kind="fields">
                  {[{ id: game.awayTeamId, name: game.awayName }, { id: game.homeTeamId, name: game.homeName }].map((team) => (
                    <Card key={team.id} pad="sm" className="min-w-0">
                      <DataTable
                        data-desk="box"
                        caption={`${team.name} in simulation ${picked.simNo}`}
                        showCaption
                        numeric
                        dense
                        columns={[{ key: "player", header: "Player", rowHeader: true }, ...MARKETS.map((m) => ({ key: m, header: HEADERS[m], nowrap: true }))]}
                        empty="No player projections for this team."
                        rows={box.rows
                          .filter((r) => r.teamId === team.id)
                          .map((r) => ({ key: r.playerId, cells: { player: r.fullName, ...Object.fromEntries(MARKETS.map((m) => [m, <Cell key={m} cell={r.cells[m]} />])) } }))}
                      />
                    </Card>
                  ))}
                </Grid>
              </Section>
            </>
          );
        })()
      )}
    </Page>
  );
}
