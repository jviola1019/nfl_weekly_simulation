# nfl_play_realism_v1: the retry on 2022

Written on 2026-12-26, before the 2022 play-by-play was downloaded. The protocol, its limits and the build
seasons (2018 to 2021) are unchanged. The owner approved one retry if 2023 failed.

## What failed on 2023

`result_2023.json`, engine at commit `3cc6515`: 40 of 42 checks passed.

| Check | Simulated minus real | 90% interval | Limit |
|---|---|---|---|
| Possessions that end in a score, points of percentage | -1.79 | -2.83 to -0.78 | 2.5 |
| Possessions that end in a turnover, points of percentage | +1.22 | +0.54 to +1.89 | 1.5 |

## What was wrong, and what changed

1. **Turnovers followed team strength too closely.** A weaker team drew more plays with bad expected points, and a
   turnover has the worst. In real games the turnover share barely moves with the expected total (11.4 to 12.1 per
   100 possessions from the lowest totals to the highest). The engine now learns how often each kind of outcome
   goes with market-implied points, from the build seasons (`pe_response`), and does the same for pace.
2. **Late-game choices lost sight of the score.** Real snaps from teams that needed a touchdown were drawn for teams
   that needed a field goal, and the reverse. The lead is now the last thing a late-game table gives up, and a
   deficit of 9 to 11 is kept apart from 12 or more.
3. **Halves ended too easily.** A team short of time now hurries as the real snap's team did, instead of losing the half.
4. **Four defects found by a review of the code:** a punt that ended a real half could become a turnover on downs, a
   short penalty kept its first down at a longer distance, a half's last snap could count as a first down, and gate 1's
   box score check could not fail. That check is now a real one, so the gate is stricter than on 2023. It covers
   the games that get player names, from week 5 on.

## What was used to choose the changes

Seasons 2018 to 2021, and 2023 after its test. No 2022 figure was looked up, tabulated or used. The nflverse schedule
file (`games.csv`), which holds every season's scores and closing lines, was already on disk; its 2022 rows were not read.

## Rehearsals with the changed engine

These are development results on seasons already used, not tests.

- **2023 again, built on 2018 to 2021, 600 games a matchup:** all 42 checks pass. The closest is possessions that end in
  a score, -1.43 with an interval of -2.48 to -0.44 against a limit of 2.5. Turnovers are +0.17.
- **2021, built on 2018 to 2020, 500 games a matchup:** 39 of 42 pass. Fourth-down tries (-0.23 a team, interval down to
  -0.32 against 0.25), the first quarter's share of points (+1.9) and the fourth quarter's (-3.1) fail. The first engine
  failed five there, not counting the first-touchdown limit that Amendment 1 changed. 2021 itself had more fourth-down
  tries and later scoring than the seasons before it, which a pool of earlier seasons cannot know. The same can happen
  on 2022.
- **Known and not gated:** simulated games end within 8 points about 47% of the time, against 46% to 54% in real seasons.

## Rules for the run

- One run, from the commit that holds this file, with the protocol's settings (2,000 simulated games a matchup).
- The result is written to `result_2022.json` and committed whatever it says.
- If it fails, no number from the engine and no replay reaches a page.

## Outcome (added after the run)

**The retry failed.** `result_2022.json`, engine at commit `1deb5d2`, run once: 40 of 42 checks passed.

| Check | Result | Limit |
|---|---|---|
| Second quarter's share of points, simulated minus real | -1.87 points of percentage, 90% interval -3.15 to -0.60 | interval inside 2.5 |
| Calibration slope of the live chances | 0.795 | 0.80 to 1.20 |

The slope misses by 0.005. The limits were fixed before 2023 was downloaded and are not being moved. Scoring and turnover
shares, which failed on 2023, pass on 2022 (-1.07 and +0.20).

- **2022's second quarters** held 32.6% of the points; the engine put 30.7% there.
- **The live chances** were a little too confident, and no better than a five-term formula built on the lead, the time
  left, the spread and the ball's position (Brier skill +0.1%, interval -1.4% to +1.8%).
- **Touchdown scorers passed on both seasons** against a player's own scoring rate: anytime +7.1% on 2022, first
  touchdown +4.6%. That is one part of a test the engine failed as a whole, so it is a lead for a new test and not a pass.

Both approved runs are used. By the rule fixed beforehand, no replay is shown and no number from this engine reaches a
page. Another attempt needs a new protocol on a season not used here, and would have to say it is the third.
