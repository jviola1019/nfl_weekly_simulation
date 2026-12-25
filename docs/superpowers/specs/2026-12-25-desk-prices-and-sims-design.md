# Desk: prices and simulations

Date: 2026-12-25. Status: built on a branch, for review. Not merged or deployed.

## What the owner asked for

An odds system that shows the best bets and the best book, player props in every simulation, and better tabs and spacing, in the same style as his Christmas Day page.

## What it does

The private desk has three tabs.

| Tab | Address | What it answers |
|---|---|---|
| Board | `/desk` | What the desk already showed. Unchanged |
| Prices | `/desk/prices` | Which book is best for a bet, what a fair price would be, and which book costs least overall |
| Simulations | `/desk/sims` | What a whole simulated game looks like, with every player's numbers against his line |

- **Prices.** Each bet is one ruler. The white line is a fair price, each tick is a book, and gold is the best of the books the reader ticked. A book is compared by the value of its own line and price, so a worse payout on an easier line can still win.
- **Simulations.** Each square is one kept game. The wall sorts by the home margin or by any player's number, so the blue share is the chance. A square opens that game's box score.
- Everything works as links and forms, without client JavaScript.

## Where the numbers come from

| Table | Written by | Holds |
|---|---|---|
| `players`, `markets`, `venues` | `R/box_scores.R` | Who, what and which book |
| `prop_projections` | same | Mean, median, line and 21 quantiles over all trials |
| `prop_line_probs` | same | The chance of over and of a push at each line, over all trials |
| `sim_samples` (new) | same | 400 whole games per matchup: the score and every player's numbers |
| `odds_snapshots` | same | Each price the run saw, one row per side |

The five prop tables are optional in a weekly bundle (bundle schema 1.1.0), so older bundles still load. The engine's draws did not change: the first 400 trials are kept as they were.

## Rules it keeps

- **Unvalidated is said on both screens.** No prop market has passed a pre-registered backtest. A value holds only if our chance is right, and the page says so.
- **Nothing public.** Both screens need sign-in. No public page shows a price, a pick or a stake, and neither screen suggests a stake.
- **No prices in CI bundles.** `weekly-sim.yml` uploads its bundle publicly, so prices and the books' own lines are left out whenever `CI` is set. A run on the owner's machine keeps them.
- **A price is judged only with the chance at its own line.** A quote without one is counted and left out.
- **Prices taken after kickoff are not used.**
- **Test data is plainly invented.** The committed fixture has "Fixture Passer LA" and "Fixture Book A".

## Left out, and why

- **The 3D replay and its Blender models.** The engine simulates scores and player totals, not plays, so there is nothing to replay. The design rules also ban WebGL, and it would add a dependency. The owner decides whether to lift those rules.
- **A parlay builder and Score fit.** Both wait for the owner's legal review.

## Limits

- A player is drawn with the game total and not with his teammates, so a team's receiving yards need not add up to its passing yards. The page says this.
- With 400 kept games, a share on the wall can sit 5 points from the full run's. The chances on Prices use every trial.
- `sim_samples` adds an estimated 8 MB to a full week's bundle (from the fixture's size per player). It has not been measured on a real week.
- No real week has been run through this yet. It was tested on the engine's test game and on the invented fixture.
