# Simulated play-by-play, and one 3D replay

Date: 2026-12-25. Status: **step 1 built and failed its test, 2026-12-26.** The owner approved the plan on 2026-12-25 ("Do all"), with `three` allowed in the replay folder once the engine passes. It failed on 2023 and on the one retry, 2022 (`reports/2026-12-25/play-realism-v1/RETRY.md`), so steps 2 and 3 were not shipped. Later on 2026-12-26 the owner asked for all of it anyway: the screens, the 3D replay and `three` are in the repository, switched off by `RUN_PLAY_ENGINE`, and the page says that the engine failed.

## The question

Should this product showcase WebGL and simulate games play by play?

**Recommendation: yes to both, in that order.** Build the play engine first, because it makes the numbers better. Then use WebGL for one thing only: replaying a simulated game, loaded when the reader taps Play.

## Why play-by-play is worth it

- **Box scores would add up.** Today each player is drawn with the game total and not with his teammates, so a team's receiving yards need not match its passing yards. Plays fix that at the source.
- **It answers questions the engine cannot answer now:** quarter lines, when a pick gets decided, who scores first, and what a halftime score does to a player's chances.
- **There is something to replay.** Without plays, a 3D game would be decoration.

## Why WebGL was banned, and what changes

Audit item U5 (2026-09-28) removed a three.js background that was decoration, came from an outside CDN without an integrity check, and kept running for readers who ask for reduced motion. The slop scan has blocked `three` since. Those reasons still hold for backgrounds and effects. They do not apply to a replay that is content, self-hosted and off until tapped.

| Rule | Now | Proposed |
|---|---|---|
| Decorative WebGL, particles, moving backgrounds | Banned | Still banned |
| `three` | Banned everywhere | Allowed in one folder, `web/src/components/replay/` |
| When it loads | n/a | Only after a tap. Never part of a page's first load |
| Reduced motion, no WebGL, slow phone | n/a | The flat field replay, with the same plays |
| Source | n/a | A pinned npm package, no CDN |

Cost, measured on the Christmas page's files (gzip): 141 KB of code and 221 KB of models, plus about 25 KB for 24 games of plays. The game page already missed its 2.5 s loading target in the October B2 measurements, so none of this may load up front.

## What the test showed

The Christmas page has a play simulator, but it should not be copied over as it is. It was compared with real games on 29 measures: 9,000 simulated games against 2026 weeks 1 to 8 (121 games). A second version was tried with one strength dial per team, tables from 2024 only, and none of the dials that force the plays to match betting lines.

| Measure | Christmas page | One dial per team | Real 2026, weeks 1–8 |
|---|---|---|---|
| Went for it on 4th down | 34.1% | 20.0% | 20.1% |
| Possessions lost on downs | 14.5% | 6.2% | 5.6% |
| Possessions ending in a field goal | 14.6% | 19.8% | 15.9% |
| Third downs converted | 36.9% | 37.3% | 40.5% |
| Pass share | 56.8% | 60.4% | 60.4% |
| Points per game | 45.3 | 49.1 | 46.1 |
| Games decided by exactly 3 | 10.0% | 8.7% | 16.5% |
| Measures within 2 standard errors | 17 of 29 | 20 of 29 | |

- **What went wrong on the page:** to hit the market's totals and player lines, field goal tries were turned into fourth-down gambles. The scores look right and the plays do not.
- **What this proves:** the simpler design is closer, and still not good enough. It kicks too many field goals, converts too few third downs and scores 3 points too many.
- **What it does not prove:** those weeks have now been looked at, so they cannot be the final exam.

## Design

1. **Plays come from real plays.** Yards, run or pass, fourth-down choices and the clock are drawn from nflverse tables by down, distance, field position, score and time left. The yards tables must know the down and distance, which the Christmas engine's do not. That is the likely cause of the third-down gap.
2. **One strength number per team.** No dial may change how plays look in order to hit a betting line.
3. **The existing engine still sets the score.** The play engine makes many games, and games are kept so that their final scores follow the existing engine's score distribution. Win chances, spreads and totals do not change.
4. **Players share the ball.** Each play goes to one player by his share of targets or carries, so box scores add up.
5. **No new R package and no compiler.** Base R, stepping many games at once.
6. **Bundle:** one optional weekly table, `sim_plays`, with 24 whole games per matchup. Older bundles still load.

## The gate, set before building

The full test is in `reports/2026-12-25/play-realism-v1/PROTOCOL.md`, with its numbers in `backtest/eval_windows/nfl_play_realism_v1.json`. In short:

- **Build on** 2018 to 2021. **Test once on** 2023. If it fails, one retry on 2022.
- **Seven gates, all must pass:** the books balance, weighting is light, league rates are close, quarters, live chances, touchdown scorers, and a classifier that cannot tell simulated drives from real ones.
- **If it fails,** it is reported as failed, the replay is not shown, and no number from it reaches a page.
- **Passing means the plays look like football.** It does not mean a player price is right. Props stay unvalidated until their own pre-registered backtest.

## Build order

| Step | What | Done when |
|---|---|---|
| 1 | Freeze this gate and the 29 measures in `backtest/` | The file is committed before any engine code |
| 2 | `R/play_engine.R`, tests first | Yards, points and clock add up in every test game |
| 3 | Run the gate once | The report is committed, pass or fail |
| 4 | `sim_plays` in the bundle, and box scores from plays on `/desk/sims` | Database and browser tests pass |
| 5 | Flat field replay on the game page, no WebGL | Works by keyboard, with reduced motion, and without JavaScript as a play list |
| 6 | 3D replay in its one folder, tap to load | First load is unchanged in bytes, and it holds 30 frames a second on the owner's phone |

Each step is its own draft pull request. Steps 1 to 5 need no new dependency and no rule change.

## Approaches considered

- **3D first, on the Christmas engine.** Fastest to show, but it would put games on screen that go for it on fourth down far too often. Rejected.
- **Flat replay only, never WebGL.** Cheapest, and it keeps the rule whole. It is step 5 here, so stopping there is a real option.
- **WebGL across the site.** Slower pages and the look the audit removed. Rejected.
- **Plays first, one 3D screen last (recommended).**

## Owner decisions, 2026-12-25

1. Build the play engine to the gate above: yes.
2. Allow `three` in the one replay folder: yes, once the gate has passed.
3. Who sees simulated games: everyone, on game pages, without picks, prices or stakes.

## Limits

- The standard errors come from resampling whole games 60 times.
- The second version used invented, league-average players. Real rosters are untested.
- The 3D replay has only been drawn by a software renderer. Its speed on a phone is not measured.
