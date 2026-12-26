# NFL Game Prediction Model

> **Status (2026-09-29): unvalidated research model.** Earlier accuracy and calibration figures were withdrawn after an audit found no reproducible evidence for them. See `docs/EVIDENCE_LEDGER.md` and `reports/2026-09-28/AUDIT.md`. Validated numbers will appear here only after the pre-registered backtest passes its gates.

![CI](https://github.com/jviola1019/nfl/actions/workflows/ci.yml/badge.svg)

A statistical model for predicting NFL game outcomes using Monte Carlo simulation and data-driven analysis.

**Version**: 2.9.0
**R Version Required**: 4.3.0+ (tested on 4.5.1)
**Status**: Unvalidated research model (see the banner above)

---

## Documentation

- **[GETTING_STARTED.md](GETTING_STARTED.md)** - Quick start guide, IDE setup, troubleshooting
- **[DOCUMENTATION.md](DOCUMENTATION.md)** - Complete technical reference, methodology, validation results
- **[docs/API.md](docs/API.md)** - Function reference for developers
- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** - System architecture and design decisions

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                     USER INTERFACE                              │
│  run_week.R (Entry) │ config.R (Params) │ Web bundle (bundles/)│
└───────────────────────────────┬─────────────────────────────────┘
                                │
┌───────────────────────────────▼─────────────────────────────────┐
│                   SIMULATION ENGINE                             │
│  NFLsimulation.R: Monte Carlo + Gaussian copula                 │
│  • simulate_game_nb()    • calc_injury_impacts()                │
│  • score_weeks()         • safe_hourly() (weather)              │
└───────────────────────────────┬─────────────────────────────────┘
                                │
┌───────────────────────────────▼─────────────────────────────────┐
│                   MARKET ANALYSIS                               │
│  NFLmarket.R: Market comparison + Kelly staking                 │
│  • build_moneyline_comparison_table()                           │
│  • shrink_probability_toward_market() (70% base, unvalidated)   │
│  • conservative_kelly_stake() (1/8 Kelly)                       │
└───────────────────────────────┬─────────────────────────────────┘
                                │
┌───────────────────────────────▼─────────────────────────────────┐
│                   VALIDATION & METRICS                          │
│  NFLbrier_logloss.R: scoring only — see docs/EVIDENCE_LEDGER.md │
└─────────────────────────────────────────────────────────────────┘
```

**Key Statistical Methods:**
- **Score Distribution**: Negative binomial (captures overdispersion)
- **Correlation**: Gaussian copula (rho ≈ -0.15)
- **Calibration**: GAM spline (calibrator currently invalid, audit M4; disabled in Phase 1)
- **Shrinkage**: 70% base market weight, 30% model weight (`SHRINKAGE` in config.R; unvalidated, see `docs/EVIDENCE_LEDGER.md` C-SHRINK)
- **Staking**: 1/8 Kelly with 10% max edge cap
- **Player Props**: Correlated with game simulation via Gaussian copula (v2.9.0)
- **Vigged Lines**: Model moneylines with ~10% juice (market-realistic)

---

## Quick Start

### Installation (2 minutes)

```bash
# Clone the repository
git clone https://github.com/jviola1019/nfl.git
cd nfl

# Install dependencies using renv (recommended)
R -e "install.packages('renv'); renv::restore()"
```

### Audit Verification (CI-friendly)

```bash
./scripts/audit_verify.sh
```

This fail-fast wrapper checks the governance pass reasons in `R/utils.R` and, when `Rscript` is available, runs full testthat + audit verification.


### Run Weekly Analysis


```bash
# Run for current week (uses config.R defaults)
Rscript run_week.R

# Or specify week and season
Rscript run_week.R 15        # Week 15, current season
Rscript run_week.R 15 2024   # Week 15, 2024 season
```

The run writes:
- **Web bundle**: `bundles/<season>-w<WW>-sim-<UTC stamp>/` (`R/sim_bundle.R`): per game the no-vig market (C0) and the simulator (C3, unvalidated) win probabilities, the simulated margin and total distributions, and the run's source status. The console prints the bundle path and its QA result.
- **Audit tables**: `artifacts/baseline_games.csv` (the model vs market comparison, with paper stakes: 1/8 Kelly in tracking units, `STAKING_MODE = "paper"`, not betting advice) and `artifacts/baseline_props.csv` (player props, when `RUN_PLAYER_PROPS`).

View the results offline in the local web app (the HTML report was retired at checkpoint A8):

```bash
cd web
npm ci            # once, with a network
npm run local     # http://127.0.0.1:3000, no network needed
```

See [web/README.md](web/README.md) for what `npm run local` does and its settings.

**For detailed setup**: See **[GETTING_STARTED.md](GETTING_STARTED.md)** for IDE setup (RStudio + VS Code) and troubleshooting.

---

## Model Accuracy

**Status**: Unvalidated. The accuracy and calibration figures previously shown here were withdrawn 2026-09-28 after an audit found no reproducible evidence for them (`docs/EVIDENCE_LEDGER.md`). Validated numbers will appear here only after a pre-registered backtest passes its promotion gates.

**First pre-registered game backtest (`nfl_games_v1`, 2026-09-29):** on 2023–2024, no independent model (Elo, EPA GLM, their ensemble) or market blend beat the no-vig closing moneyline on Brier score. The simulator itself joins in `nfl_games_v2` once it is point-in-time (Phase 1b). Details: `reports/2026-09-29/backtest-games-v1/RESULT.md`.

**See [DOCUMENTATION.md](DOCUMENTATION.md)** for methodology; treat any figures there as unvalidated until `docs/EVIDENCE_LEDGER.md` says otherwise.

---

## How the Model Works (Simple Explanation)

### Step 1: Collect Data
- Downloads play-by-play data for all NFL games (2002-present)
- Gets current injury reports from nflverse
- Fetches weather forecasts for outdoor stadiums
- Loads team rosters and depth charts

### Step 2: Calculate Team Strength
The model evaluates each team using:

**Offensive Metrics:**
- Points per game (recent games weighted more heavily)
- Yards per play and explosive play rate
- Red zone touchdown conversion rate
- Third down conversion efficiency

**Defensive Metrics:**
- Points allowed per game
- Yards allowed per play
- Red zone defense efficiency
- Pass rush effectiveness vs opponent pass protection

**Situational Factors:**
- Strength of schedule (how good the opponents were)
- Recent form (last 3 games count more than games from month ago)
- Home field advantage (average +2.3 points)
- Rest days (teams on short rest penalized -0.85 points)
- Bye week recovery bonus (+1.0 points)

### Step 3: Adjust for Current Conditions

**Injuries** (unvalidated config values; see `docs/EVIDENCE_LEDGER.md`):
- Quarterback out: -7.2 points on average
- Skill positions (WR/RB/TE): -0.55 points per injured starter
- Offensive/defensive line: -0.65 points per injured starter
- Secondary (CB/S): -0.45 points per injured starter
- Linebackers/edge rushers: -0.50 points per injured starter

**Weather** (unvalidated config values; see `docs/EVIDENCE_LEDGER.md`):
- Indoor dome: +0.8 points to total scoring
- High wind (>15 mph): -1.0 points to passing offense
- Cold temperature (<32°F): -0.5 points to total scoring
- Rain or snow: -0.8 points to total scoring

**Other Adjustments:**
- Division rivalry games: -0.2 points (games tend to be closer)
- All adjustment sizes are unvalidated until a backtest passes its gates (`docs/EVIDENCE_LEDGER.md`)

### Step 4: Run Monte Carlo Simulation

For each game:
1. Calculate expected points for home and away teams
2. Run 100,000 simulated games using statistical distributions
3. Account for score correlation (teams don't score independently)
4. Calculate win probability from simulation results

**Why 100,000 simulations?**
- Captures the full range of possible outcomes
- Provides reliable confidence intervals
- Accounts for randomness inherent in football

### Step 5: Calibrate Probabilities

Raw model probabilities are adjusted using isotonic regression to ensure they match real-world outcomes. This step prevents overconfidence.

---

## Configuration

`Rscript run_week.R` simulates the upcoming week from the nflverse schedule; `Rscript run_week.R <week> <season>` names one. Edit `config.R` to change the model's settings, for example:

```r
N_TRIALS <- 100000         # Simulation count
```

All model parameters (injuries, weather, rest, etc.) are unvalidated until a backtest passes its gates; see `docs/EVIDENCE_LEDGER.md`. See [DOCUMENTATION.md](DOCUMENTATION.md) for complete parameter details.

---

## Statistical Validation

Methods earlier parameter work reported using (results unvalidated; see `docs/EVIDENCE_LEDGER.md`):
- 10-fold cross-validation (sample and results withdrawn 2026-09-28; see docs/EVIDENCE_LEDGER.md)
- Permutation testing (p < 0.05 required)
- Effect size analysis

**Validation**: the pre-registered walk-forward backtest (`backtest/`):
```bash
Rscript backtest/walk_forward.R --window backtest/eval_windows/nfl_games_v1.json --stage dev --out <dir>
```

See [DOCUMENTATION.md](DOCUMENTATION.md) for complete validation methodology.

---

## Troubleshooting

**Common issues and detailed troubleshooting**: See **[GETTING_STARTED.md](GETTING_STARTED.md#troubleshooting)**

**Quick fixes**:
- `"could not find function 'year'"`: Run `install.packages("lubridate")`
- `"could not find function '%>%'"`: Run `install.packages("dplyr")`
- `"unused argument (seasons_missing)"`: Update to v2.5 - API fixed
- No predictions: Check `WEEK_TO_SIM` and `SEASON` in config.R
- Tests fail with path errors: Ensure `tests/testthat/setup.R` exists

**One-command audit verification (CI entrypoint)**:
```bash
./scripts/audit_verify.sh
```

This runs, in order:
- Schema + invariant tests (`scripts/verify_repo_integrity.R`)
- Analytical calibration tests (`tests/testthat/test-calibration.R`)
- Report structural checks (`scripts/audit_verify.R`)

The shell wrapper fails fast (`set -euo pipefail`) and prints a machine-readable summary line:
`AUDIT_VERIFY_SUMMARY={"schema_invariant":"PASS|FAIL","analytical_calibration":"PASS|FAIL","report_structural":"PASS|FAIL","overall":"PASS|FAIL"}`

**Additional integrity checks**:
```bash
Rscript scripts/run_matrix.R  # Should show 11/11 passed (golden-master needs network)
```

---

## Complete File Inventory

### Entry Points (Run These)
| File | Purpose |
|------|---------|
| `run_week.R` | **PRIMARY ENTRYPOINT** - Weekly prediction pipeline |
| `config.R` | All tunable parameters (SEASON, WEEK, N_TRIALS, etc.) |

### Core Engine (7,800+ lines each)
| File | Purpose |
|------|---------|
| `NFLsimulation.R` | Monte Carlo simulation engine; computes probabilities, the comparison inputs and the draws behind the score distributions |
| `NFLmarket.R` | Market comparison and paper Kelly staking (`build_moneyline_comparison_table`) |
| `NFLbrier_logloss.R` | Brier score, log loss, calibration metrics (~1,150 lines) |
| `injury_scalp.R` | Injury data loading with fallback sources |

### R Package Modules (`R/`)
| File | Purpose |
|------|---------|
| `R/utils.R` | **CANONICAL** - Core utilities (clamp, odds, Kelly, shrinkage) |
| `R/logging.R` | Structured logging (log_info, log_warn, log_error) |
| `R/data_validation.R` | Data quality tracking and validation |
| `R/playoffs.R` | Playoff round detection and game type handling |
| `R/date_resolver.R` | Timezone-safe datetime parsing |
| `R/bundle_writer.R` | Writes and validates R -> web bundles (`contracts/schema/`) |
| `R/sim_bundle.R` | The simulator's weekly bundle, written by `run_week.R` |
| `R/box_scores.R` | Player projections, whole simulated games and the prices a run saw, for that bundle |
| `R/play_pool.R`, `R/play_engine.R`, `R/play_players.R` | Simulated games, one real snap at a time, and who had the ball |
| `R/play_bundle.R`, `R/play_week.R` | Every game of a week played out for the bundle, and its summaries |
| `R/prop_keys.R` | Canonical team abbreviations and exact player-id resolution for prop quotes |
| `R/prop_pricing.R` | Devig per venue, Kalshi taker fee, EV at the best fresh quote |

### Verification Scripts (`scripts/`)
| File | Purpose |
|------|---------|
| `scripts/verify_repo_integrity.R` | Schema + invariant verification (35 checks) |
| `scripts/verify_requirements.R` | Package dependency validation |
| `scripts/audit_verify.R` | R implementation for audit structural checks |
| `scripts/audit_verify.sh` | CI shell entrypoint: fail-fast audit verification + summary |
| `scripts/run_matrix.R` | Execute all artifacts, record PASS/FAIL |

### Test Suite (`tests/testthat/`)
| File | Purpose |
|------|---------|
| `tests/testthat/setup.R` | Test infrastructure - loads R/ modules |
| `tests/testthat/test-utils.R` | Tests for R/utils.R functions |
| `tests/testthat/test-data-validation.R` | Tests for data quality tracking |
| `tests/testthat/test-playoffs.R` | Tests for playoff detection |
| `tests/testthat/test-date-resolver.R` | Tests for datetime parsing |
| `tests/testthat/test-game-type-mapping.R` | Tests for game type constants |

### Game Backtest (`backtest/`)
| File | Purpose |
|------|---------|
| `backtest/walk_forward.R` | Pre-registered walk-forward shootout: `--stage dev` (Tune only) or `--stage score` (needs the committed, hash-matching protocol) |
| `backtest/build_inputs.R` | Builds `backtest/data/` from nflverse release files, records sha256 in `SOURCES.json` |
| `backtest/candidates/` | C0 market, C1 Elo, C2 EPA GLM |
| `backtest/blends.R`, `backtest/calibrators.R` | E1/B1/B2 blends and nested walk-forward calibrators |
| `backtest/metrics.R`, `backtest/controls.R` | Paired block bootstrap, DM-HLN, BH, ECE, CLV; leak canary, shuffled labels, market copy |
| `backtest/eval_windows/nfl_games_v1.json` | Hash-locked windows, data and protocol |
| `backtest/prospective.R` | Weekly bundle of unplayed games from the v1 candidates (never predicts a played game) |
| `backtest/build_odds_archive.R` | Builds `backtest/data/odds_archive/` (ESPN game openers and closes, 2023-2024 only; refuses 2025) with the sha256 of every raw response in `SOURCES.json` |

### Keyless Odds Layer (`R/odds/`)
| File | Purpose |
|------|---------|
| `R/odds/http.R` | The only HTTP layer for ESPN and Kalshi (nflverse downloads go through nflreadr): truthful user agent, 20 s timeout, at most 1 request/second per domain, backoff on 429/5xx, no workaround for a 403 or a challenge page, raw sha256 per successful response (error responses are recorded by status and error text) |
| `R/odds/snapshots.R` | The `odds_snapshots` shape, market and venue vocabulary, validation |
| `R/odds/closing.R` | The closing rule: last snapshot at or before kickoff at the same line; over 60 minutes is stale |
| `R/odds/provider.R`, `provider_nflverse.R`, `provider_espn_core.R`, `provider_kalshi.R` | One provider interface and the three keyless sources |
| `R/odds/capture.R`, `scripts/capture_odds_raw.R` | Forward capture (`odds-capture.yml`) as a caller of the providers |
| `R/odds/archive.R` | The decision-time archive builder, coverage report and verifier |
| `scripts/odds_live_smoke.R`, `tests/live/` | Manual live smoke test (never part of `run_tests.R`) |
| `docs/odds-sources.md` | Endpoints, rate limits, coverage and the terms-of-service matrix |

### Data Contract and Web App (`contracts/`, `web/`)
| File | Purpose |
|------|---------|
| `R/bundle_writer.R` | Validates rows against `contracts/schema/` and writes `bundles/<cycle_id>/` with a hash-pinned manifest |
| `scripts/write_backtest_bundle.R` | Backtest bundle from `reports/2026-09-29/backtest-games-v1/` and the evidence ledger |
| `contracts/schema/` | JSON Schemas generated from `web/src/db/schema.ts` (`npm run contracts:export`) |
| `contracts/fixtures/` | Shared valid/invalid rows for both validators, and the fixture bundles CI ingests |
| `data/reference/teams.csv` | 32 franchises with division and time zone |
| `web/` | Broadcast Line site and private desk (Next.js, Drizzle, Postgres); see `web/README.md` |

### Validation Scripts (Model Testing)
| File | Purpose |
|------|---------|
| `ensemble_calibration_implementation.R` | Builds the ensemble calibrator (invalid: fit on outcome-leaked data, audit M4; removed in Phase 1b) |
| `validation/injury_ab_comparison.R` | A/B check to run before enabling snap-weighted injuries |
| `validation/primetime_significance_test.R` | Significance check to run before enabling primetime adjustments |

### Utility Scripts
| File | Purpose |
|------|---------|
| `r451_compatibility_fixes.R` | R 4.5.1 compatibility patches |
| `final_verification_checklist.R` | Pre-deployment verification |
| `comprehensive_code_validation.R` | Code quality checks |
| `comprehensive_r451_test_suite.R` | R version compatibility tests |
| `production_deployment_checklist.R` | Production readiness checks |

### Documentation
| File | Purpose |
|------|---------|
| `README.md` | This file - project overview |
| `GETTING_STARTED.md` | IDE setup guide (RStudio + VS Code) |
| `DOCUMENTATION.md` | Complete technical methodology |
| `CLAUDE.md` | **AUTHORITATIVE** - Agent context and API reference |
| `CHANGELOG.md` | Version history and fixes |
| `reports/history/AUDIT.md` | Superseded file classification/inventory audit (current: `reports/2026-09-28/AUDIT.md`) |

### Configuration & Environment
| File | Purpose |
|------|---------|
| `DESCRIPTION` | R package metadata |
| `renv.lock` | Package versions for reproducibility |
| `renv/` | renv configuration (library excluded from git) |
| `.lintr` | lintr configuration (120 char lines) |
| `.gitignore` | Git ignore rules |
| `.github/workflows/ci.yml` | GitHub Actions CI workflow |
| `.vscode/settings.json` | VS Code R extension settings |
| `.vscode/launch.json` | VS Code debug configuration |

### Generated Outputs (gitignored)
| Directory | Purpose |
|-----------|---------|
| `run_logs/` | Execution logs from run_matrix.R |
| `bundles/` | Weekly web bundles written by `run_week.R` (`R/sim_bundle.R`); `npm run local` ingests them |
| `*.rds` | Cached validation results |

---

## Data Sources

All data is obtained from the nflverse project (publicly available):

- **Play-by-play data**: nflreadr package (https://nflreadr.nflverse.com/)
- **Injury reports**: nflreadr::load_injuries() (updated weekly)
- **Schedule data**: nflreadr::load_schedules()
- **Team rosters**: nflreadr::load_rosters()

**Data Coverage**: 2002-2025 (complete historical records)
**Update Frequency**: Injury reports updated Tuesday-Friday during season
**Reliability**: Official NFL data aggregated by the nflverse community

### Injury Data System

The model uses a flexible injury loading system with multiple fallback options:

**Configuration** (`config.R`):
```r
INJURY_MODE <- "auto"  # Options: auto, off, last_available, manual, scalp
```

**Modes**:
- `auto` (default): Use nflreadr with automatic fallback to last available season
- `off`: Disable injury adjustments entirely
- `last_available`: Use most recent season with available data
- `manual`: Load from local file specified by `INJURY_MANUAL_FILE`
- `scalp`: Use current week practice/game status (experimental)

**Sources**:
- [nflreadr injury documentation](https://nflreadr.nflverse.com/reference/load_injuries.html)
- [nflverse data repository](https://github.com/nflverse/nflverse-data)

**Fallback Behavior**:
- If current season returns 404, automatically uses last available season
- The run's source status records the fallback (the local app's /data-health page shows it)
- Zero injury impact used only when no data available from any season

---

## Requirements

- **R Version**: 4.3.0+ (tested on 4.5.1)
- **RAM**: 8 GB minimum
- **Packages**: Managed via `renv.lock` - run `renv::restore()` to install

**See [GETTING_STARTED.md](GETTING_STARTED.md#requirements) for complete system requirements.**

---

## License & Credits

This model is built on publicly available NFL data from the nflverse project. All statistical methods are documented in peer-reviewed literature.

**nflverse Project**: https://github.com/nflverse
**Statistical Methods**: Hierarchical Bayesian modeling, Monte Carlo simulation, isotonic regression calibration

---

## Updates & Maintenance

**Current Version**: 2.6.7 (January 2026)

**Recent fixes (v2.6.7)**:
- **CRITICAL**: Disabled snap weighting by default (`USE_SNAP_WEIGHTED_INJURIES <- FALSE`)
- Snap weighting had NO validated Brier/log-loss improvement (position weights remain active)
- Fixed knitr/xfun dependency chain for GitHub Actions
- Added IDE setup troubleshooting to GETTING_STARTED.md
- Added `.kable_safe()` wrapper for graceful knitr fallback

**Previous fixes (v2.6.6)**:
- Fixed `run_week.R` hanging after loading injury data
- Optimized weather coefficient calculations (moved outside mutate)

**Previous fixes (v2.6.5)**:
- Fixed hardcoded shrinkage 0.6 ignoring config.R `SHRINKAGE` parameter
- Improved spline calibration loading: dedicated spline file support, unconditional mgcv load
- Centralized weather coefficients to config.R parameters
- Added `VIG` parameter to config.R
- Empty table handling in HTML export (graceful degradation instead of crash)

**Previous fixes (v2.6.4)**:
- Fixed snap percentage week extraction from nflverse_game_id
- Added utility function consolidation (clamp, safe_mu, safe_sd)
- Dynamic regression for early season predictions
- Created `scripts/verify_repo_integrity.R` with 35 schema+invariant checks
- Created `scripts/run_matrix.R` to execute all artifacts with PASS/FAIL tracking
- Fixed `R/date_resolver.R` vectorization bugs
- Updated `CLAUDE.md` as authoritative agent guide with API reference

**Previous fixes (v2.4)**:
- Fixed kickoff_local timezone bug with `safe_with_tz()` helper
- Consolidated R utility functions into `R/utils.R` (canonical source of truth)
- Added type-safe joins via `standardize_join_keys()` with proper type coercion
- Created `R/logging.R` for structured logging
- Created `R/data_validation.R` for centralized data validation

**Previous fixes (v2.3)**:
- Fixed division-by-zero in devig_2way() and Kelly calculations
- Added actionable error messages for empty comparison tables
- Added HTML report keyboard shortcuts and quick filters
- Added unit tests for EV/Kelly/de-vig validation
