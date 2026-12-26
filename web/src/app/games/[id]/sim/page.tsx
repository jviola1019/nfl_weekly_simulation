import Link from "next/link";
import { notFound } from "next/navigation";
import { DataUnavailable } from "@/components/DataUnavailable";
import { GameReplay } from "@/components/replay/GameReplay";
import { StatusBadge } from "@/components/StatusBadge";
import { Breadcrumb, Card, chipClass, ContextList, DataTable, Grid, INPUT_CLASS, Page, PageHeader, QUIET_BUTTON_CLASS, Section } from "@/components/ui";
import { runContext } from "@/lib/context";
import { playerNames, publicGame, simulatedGames } from "@/lib/data/queries";
import { pct } from "@/lib/format";
import { liveChance } from "@/lib/playSummary";
import { clockText, describePlay, DRIVE_RESULT, drives, situation } from "@/lib/simGames";

export const dynamic = "force-dynamic";
const GAME_ID = /^[0-9]{4}_[0-9]{2}_[A-Z]{2,3}_[A-Z]{2,3}$/;

export async function generateMetadata({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const { game } = GAME_ID.test(id) ? await publicGame(id) : { game: null };
  if (!game) return { title: "Game not found" };
  return { title: `Simulated games, ${game.awayTeamId} at ${game.homeTeamId}`, description: `Whole games of ${game.awayName} at ${game.homeName} played out by the simulator, snap by snap.` };
}

const PERIOD = { q1: "1st quarter", q2: "2nd quarter", q3: "3rd quarter", q4: "4th quarter", h1: "1st half", h2: "2nd half" } as const;
const QUARTERS = [{ value: 1, label: "1st" }, { value: 2, label: "2nd" }, { value: 3, label: "3rd" }, { value: 4, label: "4th" }];
const signed = (n: number) => (n > 0 ? `+${n}` : n < 0 ? `−${-n}` : "0");

/** A whole number from the address, kept inside its range; the fallback when it is not one. */
function whole(raw: string | string[] | undefined, low: number, high: number, fallback: number): number {
  const n = Number([raw ?? []].flat()[0]);
  return Number.isInteger(n) && [raw ?? []].flat()[0] !== "" && raw !== undefined ? Math.min(high, Math.max(low, n)) : fallback;
}

export default async function SimulatedGamesPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const { id } = await params;
  if (!GAME_ID.test(id)) notFound();
  const { run, game } = await publicGame(id);
  if (!run || !game) notFound();
  const query = await searchParams;
  const { list, chosen, plays, summary } = await simulatedGames(run.runId, id, whole(query.sim, 1, 999, 1));
  const ids = [...(plays ?? []).flatMap((p) => [p.player, p.passer]), ...(summary?.scorers?.players ?? []).map((p) => p.player_id)].filter((x) => x !== null);
  const names = await playerNames(ids);
  const name = (x: string) => names[x] ?? "A player";
  const here = `/games/${id}/sim`;
  const team = { away: game.awayTeamId, home: game.homeTeamId };

  // the live-chance form: the state it describes, defaulting to a tied game at the half
  const quarter = whole(query.quarter, 1, 4, 3);
  const minutes = whole(query.minutes, 0, 15, 15);
  const awayPoints = whole(query.away, 0, 99, 14);
  const homePoints = whole(query.home, 0, 99, 14);
  const ball = [query.ball ?? []].flat()[0] === "away" ? "away" : "home";
  const left = (4 - quarter) * 900 + minutes * 60;
  const chance = summary ? liveChance(summary.live, left, homePoints - awayPoints, ball) : null;
  const byFirst = [...(summary?.scorers?.players ?? [])].sort((a, b) => b.first - a.first);
  const position = chosen ? list.findIndex((g) => g.simNo === chosen.simNo) : -1;

  return (
    <Page>
      <div className="flex flex-col gap-control">
        <Breadcrumb items={[{ label: "This week", href: "/" }, { label: `${team.away} ${game.neutral ? "vs" : "at"} ${team.home}`, href: `/games/${id}` }, { label: "Simulated games" }]} />
        <ContextList items={runContext(run, { omitWeek: true })} />
      </div>
      <PageHeader
        title={`${team.away} ${game.neutral ? "vs" : "at"} ${team.home}, simulated`}
        lead={`${game.awayName} at ${game.homeName}, played out thousands of times, one snap at a time. None of these games happened, and no one of them is a prediction.`}
        aside={<StatusBadge status="unvalidated" label="Unvalidated research model" />}
      />
      <Card tone="sunken" className="flex max-w-measure flex-col gap-snug" data-sim="tests">
        <StatusBadge status="failed" label="The play engine failed its tests" />
        <p>
          It passed 42 of 44 checks on 2023 and on 2022, against limits set beforehand, and every check had to pass. It scored on too few possessions in the first test, and missed on second-quarter points and late-game chances in the second. Read the numbers here as illustration.
        </p>
      </Card>

      {plays && chosen ? (
        <Section id="replay" title={`Game ${position + 1} of ${list.length}: ${team.away} ${chosen.awayScore}, ${team.home} ${chosen.homeScore}`}>
          <GameReplay key={chosen.simNo} plays={plays} names={Object.fromEntries(ids.map((x) => [x, name(x)]))} awayId={team.away} homeId={team.home} awayName={game.awayName} homeName={game.homeName} />
          <nav aria-label="Simulated games" className="flex flex-wrap gap-snug">
            {position > 0 ? <Link className={QUIET_BUTTON_CLASS} href={`${here}?sim=${list[position - 1]!.simNo}`}>Previous game</Link> : null}
            {position + 1 < list.length ? <Link className={QUIET_BUTTON_CLASS} href={`${here}?sim=${list[position + 1]!.simNo}`}>Next game</Link> : null}
          </nav>
          <Card pad="none">
            <details>
              <summary className="flex min-h-11 cursor-pointer items-center px-4 font-semibold">All {list.length} scores</summary>
              <ul className="flex flex-wrap gap-snug p-4 pt-0">
                {list.map((g) => (
                  <li key={g.simNo}>
                    <Link href={`${here}?sim=${g.simNo}`} aria-current={g.simNo === chosen.simNo ? "true" : undefined} className={`num ${chipClass(g.simNo === chosen.simNo)}`}>
                      {`${team.away} ${g.awayScore}, ${team.home} ${g.homeScore}`}
                    </Link>
                  </li>
                ))}
              </ul>
            </details>
          </Card>
          <Card pad="none">
            <details data-sim="play-list">
              <summary className="flex min-h-11 cursor-pointer items-center px-4 font-semibold">Every play, in words</summary>
              <ol className="flex flex-col gap-stack p-4 pt-0">
                {drives(plays).map((d) => (
                  <li key={d.first} className="flex flex-col gap-snug">
                    <h3 className="font-bold">
                      {`${d.ball === "away" ? game.awayName : game.homeName}: ${d.count} ${d.count === 1 ? "snap" : "snaps"}, ${d.yards} yards. ${DRIVE_RESULT[d.outcome]}`}
                    </h3>
                    <ol className="flex flex-col gap-tight text-sm text-ink-2">
                      {plays.slice(d.first, d.first + d.count).map((p, i) => (
                        <li key={i}>
                          <span className="num text-muted">{clockText(p)}</span> {situation(p, team.away, team.home)}. {describePlay(p, name)}
                        </li>
                      ))}
                    </ol>
                  </li>
                ))}
              </ol>
            </details>
          </Card>
        </Section>
      ) : (
        <Section id="replay" title="Simulated games">
          <DataUnavailable title={list.length ? "This simulated game is unreadable" : "No simulated games in this run"}>
            {list.length ? "One of its plays failed validation, so none of it is drawn." : "They appear when the published run comes from the game simulator (run_week.R) with its play engine switched on."}
          </DataUnavailable>
        </Section>
      )}

      {summary ? (
        <>
          <Section id="live" title="Chance from any score and time">
            <Card className="flex flex-col gap-stack">
              <p data-sim="chance" className="flex flex-col gap-tight">
                <span className="num wdth-expanded text-stat font-extrabold"><span className="whitespace-nowrap">{`${team.home} ${pct(chance)}`}</span>, <span className="whitespace-nowrap">{`${team.away} ${pct(chance === null ? null : 1 - chance)}`}</span></span>
                <span className="text-sm text-ink-2">{`to win, at ${team.away} ${awayPoints}, ${team.home} ${homePoints} with ${minutes}:00 left in the ${QUARTERS[quarter - 1]!.label} quarter and ${team[ball]} ball`}</span>
              </p>
              <form method="get" action={`${here}#live`} className="grid grid-cols-2 gap-control md:grid-cols-3">
                {chosen ? <input type="hidden" name="sim" value={chosen.simNo} /> : null}
                <label className="text-sm text-ink-2">{game.awayName} points<input className={INPUT_CLASS} type="number" inputMode="numeric" name="away" min={0} max={99} defaultValue={awayPoints} /></label>
                <label className="text-sm text-ink-2">{game.homeName} points<input className={INPUT_CLASS} type="number" inputMode="numeric" name="home" min={0} max={99} defaultValue={homePoints} /></label>
                <label className="text-sm text-ink-2">Quarter<select className={INPUT_CLASS} name="quarter" defaultValue={quarter}>{QUARTERS.map((q) => <option key={q.value} value={q.value}>{q.label}</option>)}</select></label>
                <label className="text-sm text-ink-2">Minutes left in it<input className={INPUT_CLASS} type="number" inputMode="numeric" name="minutes" min={0} max={15} defaultValue={minutes} /></label>
                <label className="text-sm text-ink-2">Ball<select className={INPUT_CLASS} name="ball" defaultValue={ball}><option value="away">{game.awayName}</option><option value="home">{game.homeName}</option></select></label>
                <div className="flex items-end"><button type="submit" className={QUIET_BUTTON_CLASS}>Show the chance</button></div>
              </form>
            </Card>
          </Section>

          <Section id="periods" title="Quarters and halves">
            <DataTable
              caption="Simulated scoring by quarter and half"
              minWidth="table"
              numeric
              columns={[{ key: "period", header: "Period", rowHeader: true, nowrap: true }, { key: "away", header: `${team.away} points` }, { key: "home", header: `${team.home} points` }, { key: "awayAhead", header: `${team.away} wins it` }, { key: "level", header: "Level" }, { key: "homeAhead", header: `${team.home} wins it` }, { key: "margin", header: `Middle margin, ${team.home}` }, { key: "total", header: "Middle total" }]}
              rows={summary.periods.map((p) => ({ key: p.id, cells: { period: PERIOD[p.id], away: p.away.toFixed(1), home: p.home.toFixed(1), awayAhead: pct(p.away_ahead), level: pct(p.level), homeAhead: pct(p.home_ahead), margin: signed(p.margin), total: String(p.total) } }))}
            />
            <p className="max-w-measure text-sm text-muted">Half the simulated games fall on each side of a middle number. Overtime counts in the 4th quarter.</p>
          </Section>

          {summary.scorers ? (
            <Section id="touchdowns" title="Who scores first">
              <DataTable
                caption="Simulated touchdown scorers"
                numeric
                columns={[{ key: "player", header: "Player", rowHeader: true }, { key: "team", header: "Team" }, { key: "first", header: "First touchdown" }, { key: "any", header: "Any touchdown" }]}
                rows={[
                  ...byFirst.slice(0, 12).map((p) => ({ key: p.player_id, cells: { player: name(p.player_id), team: team[p.side], first: pct(p.first, 1), any: pct(p.anytime) } })),
                  { key: "other", muted: true, cells: { player: "Anyone else, defenses included", team: "–", first: pct(summary.scorers.first_other + byFirst.slice(12).reduce((sum, p) => sum + p.first, 0), 1), any: "–" } },
                  { key: "none", muted: true, cells: { player: "No touchdown", team: "–", first: pct(summary.scorers.none, 1), any: "–" } }
                ]}
              />
              <p className="max-w-measure text-sm text-muted">Shares come from each player&apos;s recent targets and carries. Injuries and lineup news are not in them. These chances were tested on their own and passed 13 of 15 checks on 2024, so they failed: the first scorer was not reliably better than each player&apos;s own scoring rate.</p>
            </Section>
          ) : null}

          <Section id="drives" title="How possessions end">
            <Grid kind="pair">
              <DataTable
                caption="Possessions per simulated game, by result"
                numeric
                columns={[{ key: "result", header: "Result", rowHeader: true }, { key: "away", header: team.away }, { key: "home", header: team.home }]}
                rows={([["touchdown", "Touchdown"], ["field_goal", "Field goal"], ["missed_field_goal", "Missed field goal"], ["punt", "Punt"], ["turnover", "Turnover"], ["downs", "Stopped on downs"], ["end_of_half", "End of half"]] as const).map(([key, label]) => ({
                  key, cells: { result: label, away: summary.drives.away[key].toFixed(1), home: summary.drives.home[key].toFixed(1) }
                }))}
              />
              <Card tone="sunken" className="flex flex-col gap-snug">
                <h3 className="font-bold">When a lead holds</h3>
                {([["q1", "1st"], ["q2", "2nd"], ["q3", "3rd"]] as const).map(([key, label]) =>
                  summary.holds[key] === null ? null : <p key={key}>{`The side ahead after the ${label} quarter wins `}<strong className="num">{pct(summary.holds[key])}</strong>{" of the time."}</p>
                )}
              </Card>
            </Grid>
          </Section>
          <p className="max-w-measure text-sm text-muted">
            {`From ${summary.sims.toLocaleString("en-US")} simulated games, weighted so their average margin and total match the game model's.`}
          </p>
        </>
      ) : null}
    </Page>
  );
}
