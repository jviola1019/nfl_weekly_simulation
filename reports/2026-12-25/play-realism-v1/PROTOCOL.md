# Play realism, version 1: the test, fixed before the engine exists

Protocol id: `nfl_play_realism_v1`. Written 2026-12-25, before any line of `R/play_engine.R`.
Owner approval: 2026-12-25, "Do all, using every research and validation method plausible", with the answers recorded below.

## The question

Do games simulated play by play look like real NFL games on things that matching the final score cannot force?

Passing means **the plays look like football**. It says nothing about whether a price is worth taking, and no prop market is validated by it.

## Seasons

| Season | Use |
|---|---|
| 2018 to 2021 | Build the play tables. Develop on 2018–2020 against 2021 |
| 2023 | The test, run once |
| 2022 | Untouched. One retry only, if 2023 fails (owner's choice, 2026-12-25). Both results are reported |
| 2024 | Not used here. It was looked at while this was designed |
| 2025, and 2026 player bets in weeks 9 to 18 | Sealed elsewhere. Never read here |

The 2023 play-by-play has not been downloaded when this file is committed. The game models have used 2023 scores before, so 2023 is fresh for plays, not for scores.

## What the engine is told about a test game

The closing spread and total from the nflverse schedule, and, for touchdown scorers, that season's earlier weeks. Nothing else. One strength number per team is solved so its average points match the points the lines imply. Games are then weighted so the average margin and total match the lines exactly.

## Gates: every one must pass

Because all must pass, no correction for several tests is needed. Intervals are 90%, from 2,000 resamples of whole games.

**1. Integrity.** Zero violations in every simulated game: points equal the scoring plays, player yards equal team yards, the clock never runs backwards, no fifth down, timeouts between 0 and 3.

**2. Weighting is light.** In at least 95% of games the effective sample size is at least 20% of the games simulated and no game carries more than 1% of the weight. Weighting moves no gate-3 measure by more than half its margin.

**3. League rates are close (equivalence).** The whole interval for simulated minus real lies inside the margin.

| Measure | Margin |
|---|---|
| Plays per team | ±1.5 |
| Yards per play | ±0.20 |
| Possessions per team | ±0.5 |
| Third downs converted | ±2.5 points |
| Fourth-down attempts per team | ±0.25 |
| Possessions lost on downs | ±1.5 points |
| Field goal attempts per team | ±0.30 |
| Possessions that score | ±2.5 points |
| Possessions lost to a turnover | ±1.5 points |
| Possessions that end in a punt | ±3.0 points |
| Points per game | ±3.0 |

**4. Quarters.** Each quarter's share of points is within ±2.5 percentage points (whole interval). The ranked probability score of each team's points in each quarter and half is no worse than 1% behind a history baseline (the 400 team-games of 2018–2021 with the nearest implied points).

**5. Live chances.** Ten random snaps per game, 400 continuations each. The Brier score of the home team winning is no worse than 3% behind a score-time-spread logistic model fitted on 2018–2021. The logistic calibration slope is between 0.80 and 1.20.

**6. Touchdown scorers, weeks 5 on.** For players with a target or carry in their team's last two games: the anytime Brier score is no worse than 2%, and the first-touchdown log score no worse than 5% (amendment 1), behind a shrunken touchdown-rate baseline. Expected scorers are within ±12% of actual (whole interval).

**7. Drives cannot be told apart.** A logistic classifier with folds split by game, given a drive's plays, yards, time, start, result, third downs, score and quarter, reaches an AUC of 0.60 or less.

## Reported, not gating

The other measures in `backtest/play/measures.R`, games decided by exactly 3 and exactly 7, the variogram score of the eight team-quarters, end-of-half behaviour, and how often a play had to come from a coarser table. With 272 games, "decided by exactly 3" has a standard error near 2 points, so it cannot be tested usefully.

## Why these margins

They were set from the building seasons only. From 2018 to 2021 the same measures moved by 1.4 plays, 0.18 yards per play, 0.44 possessions, 2.7 points of third-down rate, 0.42 fourth-down attempts, 1.8 points of possessions lost on downs, and 4.2 points of scoring possessions. Each margin is about one season's movement, and at least twice the interval's half width, so a good engine can pass and a poor one cannot hide.

## Rules

- The commit that freezes the engine is recorded in the result file before 2023 is downloaded.
- One run. No setting changes after it. A failure is reported as a failure.
- After a failure, the engine may be changed using 2018–2021 and what 2023 showed, then tested once on 2022.
- If both fail, no replay is shown and no number from the engine reaches a page.

## Owner's answers, 2026-12-25

- If it fails: one retry on 2022.
- If it passes: `three` may be added and WebGL allowed in the one replay folder.
- Who sees it: everyone, on game pages. No picks, prices or stakes.
- First outputs: quarter and half lines, touchdown scorers, live chances, drive results.

## Change from the design's first draft

The design proposed "26 of 29 measures within 2 standard errors or 5%". That was replaced here, before any engine code and before 2023 was read. "Within 2 standard errors" rewards small samples, and several of the 29 cannot be settled with 272 games. Equivalence margins fix both.

## Amendment 1, 2026-12-25, before 2023 was downloaded

The rehearsal (built on 2018–2020, checked on 2021, `develop_2021.json`) showed one limit that could not be met by a good engine: with one first touchdown per game, the interval for the first-touchdown score is about 4 points wide on each side, so "no worse than 2%" would fail an engine that ties the baseline. The limit is now 5%. Nothing else changed.

## What the rehearsal said

The engine failed the rehearsal on five checks: yards per play, fourth-down attempts, possessions lost on downs, and the first and fourth quarters' share of points. Those are the measures that moved between 2018–2020 and 2021 themselves: teams went for it 1.16 times a game before and 1.46 in 2021. Replaying the building seasons with their own plays, every one of these gaps shrinks to under half of its margin (yards per play, the largest, is 0.09 against 0.20). The limits were left alone.

## What was already known about 2023

The research report behind this design quoted season averages for 2023 (among them 63.1 plays, 5.3 yards per play and 11.1 drives per team by Pro-Football-Reference's definitions, 1.47 fourth-down attempts per team, and points by quarter). They were read before the engine was written. No setting was chosen from them: seasons are weighted with a half life of one season (half a season on fourth downs) because newer seasons predicted 2021 better.
