# nfl_play_scorers_v1: first and anytime touchdown scorers, tested once on 2024

Written on 2026-12-26, before the 2024 play-by-play was downloaded for this engine. Approved by the owner the same day.

## Why, and what is wrong with asking again

The play engine failed `nfl_play_realism_v1` on 2023 and again on 2022, so nothing it says was allowed on a page. Its
touchdown scorers passed their own part of that test both times. This protocol tests that part alone.

**This is the third test of the same engine, and the part was picked because it had done well.** A part picked that way
looks better than it is, so the limits here are tighter than before, there is one run, and there is no retry.

## What is tested

The engine at commit `f79ec6e`, unchanged, with `R/play_players.R` naming the players. No setting is fitted here.

- **Pool:** 2020 to 2023, the four seasons before the test, as a weekly run would use.
- **Test:** the 2024 regular season, week 5 on, every game where both teams have recent plays.
- **Known before a game:** its closing spread and total, and each player's plays in earlier weeks of 2024. Injuries and
  inactive players are not known to the engine, so a player who sat out still gets a chance. That counts against it.
- **Games simulated:** 2,000 a matchup, weighted to the closing line.
- **Baseline:** each player's own touchdowns per game so far, pulled toward the league rate and scaled by the points the
  market expected from his team. The same baseline as before.

2024 has been used elsewhere in this project (game odds backtests, and the props engine's recorded reference week). It
has not been used to build or tune this engine. The 2025 season stays shut.

## Limits: all must pass

| Check | Limit | Before |
|---|---|---|
| Integrity counts, including box scores that add up | 0 | 0 |
| Matchups with enough effective games, and none leaning on one game | at least 95% | the same |
| Anytime scorer, Brier skill against the baseline | 95% interval above 0 | 90% interval above -2% |
| First scorer, log skill against the baseline | 95% interval above 0 | 90% interval above -5% |
| Scorers expected against scorers seen | 90% interval inside 10% either way | inside 12% |
| Calibration slope of the anytime chances | 0.85 to 1.15 | not checked |

The 2023 run would have failed the tighter count limit (its interval reached -10.6%). Intervals resample whole games, 2,000 times.

A rehearsal of this script on 2023, a season the engine has already been tested on, with 400 games a matchup, missed three
of these limits: the first-scorer interval reached -0.3%, the scorer count -10.7%, and the calibration slope was 0.84. The
limits were written before it and were not changed after it. So a fail on 2024 would be no surprise.

## What happens after

- **Pass:** first and anytime chances may go on public game pages, named as this test's result and with no price or stake.
- **Fail:** they stay off the public pages.
- The result is written to `result_2024.json` and committed whatever it says. Nothing else from the engine is released by it.
