# Drives and score fit: the next Broadcast Line screens

**Date:** 2026-12-25. **Status:** draft for the owner. Nothing here is wired to a page.
**Reference:** the owner's private Christmas Day page, rebuilt in this system on 2026-12-25.

## Intent

The owner asked that the Christmas Day page be what this repository looks like next, with fewer screens and ideas that other products do not have. This records what moves over, what needs a rule changed first, and what must not move.

## What changes for a reader

Four destinations instead of nine: Drives, Paint, Build, More.

1. **Drives.** Every pick is a field strip. The right end zone carries the number that decides it, the quarters are the downs, and the text reads "3rd and 118" or "3rd, 1 catch to give". Rose is the number now, gold is the number that makes it an even chance by the next break, blue is the projected finish. One row replaces the pick, its target, its halftime mark and its tracker.
2. **What beats it.** Out of 100 simulated days on which a parlay loses, how many are lost by each pick alone.
3. **When you'll know.** The chance each pick is already decided by the end of each quarter.
4. **Score fit.** The reader shades the final scores they expect. The page lists the bets that pay on most nearly the same scores, with the share it misses and the share of its wins that fall outside.

## What fits the current rules

- Archivo, the tokens in `globals.css`, the turf strip, flat surfaces, 44px controls, light and dark. The page was rebuilt with the committed font file and token values.
- The series colours keep their meaning: blue for the market-fitted number, gold for the model's mark, rose for the actual.
- No new dependency.

## Owner decisions before any page changes

| # | Decision | Why it needs one | Recommendation |
|---|---|---|---|
| 1 | Where picks, parlays, prices and payouts appear | `web/src/lib/policy.ts` and spec §4: public pages show no picks and stakes are never public; no prop is priced until its market passes a pre-registered backtest | Behind sign-in on `/desk` only. Public pages get Score fit without prices |
| 2 | The 3D game replay | The slop scan bans `three` and WebGL (audit U5) | Leave it out, and draw the replay on the flat field |
| 3 | A joint score grid in the bundle | `score_distributions` holds the margin and the total separately; Score fit needs both teams' points together | Add `kind = 'joint'` with bins `{away, home, p}`, written by `R/sim_bundle.R` |
| 4 | Per-quarter player simulations | "Even by halftime" and "When you'll know" need them; the R engine simulates full games | Decide with the props design that is already waiting for approval |
| 5 | Live numbers | The app reads Postgres only and renders on request | A scheduled ingest of ESPN's public box score, at most one request a second |

## What must not move over

- **Choosing one outcome and re-pricing the others.** The Christmas page's "Suppose it hits" button has been removed and is not to be ported. The parlay builder and Score fit wait for the owner's legal review before either ships in a product.
- **Raw sportsbook payloads.** This repository is public. The page's price snapshot stays out of it.

## Parts already written on this branch

| File | What it is |
|---|---|
| `web/src/lib/drive.ts` | A pick's state, its down and distance, its place on the field |
| `web/src/lib/scoreFit.ts` | The match between shaded scores and a list of bets |
| `web/src/components/DriveStrip.tsx` | The strip, a server component on the existing tokens |

Each has tests that failed first. No page imports them.

## Approaches considered

- **Keep the nine tabs and restyle them.** Least work, but the reader still has to look in four places to follow one pick. Rejected.
- **Show probabilities as bars.** Familiar, but a bar cannot say what is needed next. Rejected.
- **Drives (chosen).** One row says the target, the state, the next mark and the chance, in terms a football reader already knows.

## Limits

- "Not seen elsewhere" rests on a handful of web searches on 2026-12-25, not a survey. Other products already offer a 3D field, and several apps track a pick with a progress bar.
- The numbers behind the Christmas page come from a separate simulator, not from this repository's engine. Its tests are on that page and are not evidence for this engine.
