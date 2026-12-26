#!/usr/bin/env Rscript
# =============================================================================
# Web test fixture: a simulator bundle, contracts/fixtures/bundles/weekly-sim-2024-w15
#
#   Rscript scripts/write_sim_fixture.R [out_root]   (default contracts/fixtures/bundles)
#
# NOT model output. Three 2024 week-15 games from the committed backtest inputs
# (backtest/data/games.csv) get synthetic score draws: negative-binomial quantiles at
# fixed means, paired by a fixed permutation, so the fixture is the same on every OS
# and needs no RNG or network. BUF @ DET loses its market the way NFLsimulation.R
# flags a missing line (market_available = FALSE with the model probability left in
# home_p_2w_mkt), so the web tests cover the no-market path (audit M11).
# The first two games also carry invented players, prices and kept trials (R/box_scores.R):
# the names say "Fixture", the books are "Fixture Book A" to "C", and no number is a projection
# or a real price, so the desk's Prices and Simulations screens can be tested.
# They also carry simulated plays: the real play engine run on invented snaps
# (scripts/play_fixture.R), so the simulated-games page can be tested.
# Written by the production builder (R/sim_bundle.R); test-sim-bundle.R checks that
# the committed tables equal what this script writes. Exit 1 when QA fails.
# =============================================================================

source("config.R")   # SHRINKAGE: C3 p_home_final is shrunk toward the market as in production
source("R/utils.R")  # shrink_probability_toward_market
source("R/bundle_writer.R")
source("R/odds/snapshots.R")  # the market catalog
source("R/box_scores.R")
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "R/play_bundle.R", "scripts/play_fixture.R")) source(f)
source("R/sim_bundle.R")

SF_CYCLE <- "weekly-sim-2024-w15"
SF_NOW <- as.POSIXct("2026-10-03 12:00:00", tz = "UTC")
SF_N <- 20000L
SF_SIZE <- 6
# synthetic expected points (home, away), not estimates
SF_MEANS <- list("2024_15_LA_SF" = c(23, 21), "2024_15_BAL_NYG" = c(16, 27), "2024_15_BUF_DET" = c(28, 26))
SF_NO_MARKET <- "2024_15_BUF_DET"
SF_MARKET_WEIGHT <- 0.7   # synthetic blend: 70% market

sf_draws <- function(mu_home, mu_away) {
  u <- stats::ppoints(SF_N)
  home <- stats::qnbinom(u, size = SF_SIZE, mu = mu_home)
  # 7919 is prime and coprime with SF_N, so this is a permutation of 1..SF_N
  away <- stats::qnbinom(u, size = SF_SIZE, mu = mu_away)[(seq_len(SF_N) * 7919L) %% SF_N + 1L]
  # the same shuffle for both teams: every pair stays together, and the first trials (the kept ones) are a mix
  o <- (seq_len(SF_N) * 3571L) %% SF_N + 1L
  home <- home[o]
  away <- away[o]
  list(home = home, away = away, total = home + away, margin = home - away, n_trials = SF_N)
}

sf_novig_home <- function(home_ml, away_ml) {
  q <- function(ml) ifelse(ml < 0, -ml / (-ml + 100), 100 / (ml + 100))
  q(home_ml) / (q(home_ml) + q(away_ml))
}

# Invented players: per team a passer, a runner and a receiver, with invented averages
SF_TRIALS <- 120L
SF_ROLES <- list(
  list(role = "Passer", position = "QB", markets = c(passing_yards = 231.5, rushing_yards = 14.5)),
  list(role = "Runner", position = "RB", markets = c(rushing_yards = 58.5, receptions = 2.5, anytime_td = 0.5)),
  list(role = "Receiver", position = "WR", markets = c(receiving_yards = 61.5, receptions = 4.5, anytime_td = 0.5))
)
SF_SPREAD <- c(passing_yards = 58, rushing_yards = 24, receiving_yards = 27)
SF_COUNTS <- c(receptions = 0.4, anytime_td = 0.05)

# Quantile draws under a fixed permutation, like the scores: the same on every OS, no RNG
sf_prop_draws <- function(market, line, k) {
  step <- 7919 + 2018 * k
  while (step %% 5 == 0) step <- step + 2   # odd and not a multiple of 5: coprime with SF_N, so a permutation
  u <- stats::ppoints(SF_N)[(seq_len(SF_N) * step) %% SF_N + 1]
  if (market %in% names(SF_SPREAD)) return(pmax(0, round(stats::qnorm(u, line + 2, SF_SPREAD[[market]]))))
  as.numeric(stats::qpois(u, line + SF_COUNTS[[market]]))
}

sf_props <- function(games, now) {
  draws <- list()
  quotes <- list()
  k <- 0L
  for (g in games) for (side in c("away", "home")) for (r in SF_ROLES) {
    team <- g[[side]]
    pid <- sprintf("FX-%s-%s", team, r$position)
    name <- sprintf("Fixture %s %s", r$role, team)
    for (m in names(r$markets)) {
      k <- k + 1L
      line <- r$markets[[m]]
      sims <- sf_prop_draws(m, line, k)
      # three invented books: the same bet at slightly different prices, and for yards at different lines
      offered <- if (m %in% names(SF_SPREAD)) line + c(0, 1, -1) else rep(line, 3)
      quotes[[k]] <- data.frame(player_id = pid, prop_type = m, game_id = g$id, captured_at = now - 3600, venue = "book",
                                book = c("Fixture Book A", "Fixture Book B", "Fixture Book C"), line = offered, line_over = offered, line_under = offered,
                                over_odds = if (m == "anytime_td") c(120, 105, 130) else c(-110, -105, -118),
                                under_odds = if (m == "anytime_td") c(-150, NA, NA) else c(-110, -120, -104), stringsAsFactors = FALSE)
      draws[[g$id]] <- c(draws[[g$id]], list(bs_draw_entry(pid, name, r$position, team, m, sims, SF_TRIALS, line, offered)))
    }
  }
  structure(list(), draws = draws, quotes = do.call(rbind, quotes))
}

sf_inputs <- function(games_csv = file.path("backtest", "data", "games.csv")) {
  ids <- names(SF_MEANS)
  all_games <- utils::read.csv(games_csv, stringsAsFactors = FALSE, na.strings = c("", "NA"))
  schedule <- all_games[match(ids, all_games$game_id), ]
  sims <- lapply(SF_MEANS, function(m) sf_draws(m[1], m[2]))
  final <- do.call(rbind, lapply(ids, function(id) {
    s <- schedule[schedule$game_id == id, ]
    d <- sims[[id]]
    p_model <- sum(d$margin > 0) / sum(d$margin != 0)
    p_mkt <- sf_novig_home(s$home_moneyline, s$away_moneyline)
    has_mkt <- id != SF_NO_MARKET
    data.frame(game_id = id, season = s$season, week = s$week, home_team = s$home_team, away_team = s$away_team,
               home_p_2w_model = p_model,
               home_p_2w_blend = if (has_mkt) (1 - SF_MARKET_WEIGHT) * p_model + SF_MARKET_WEIGHT * p_mkt else p_model,
               home_p_2w_mkt = if (has_mkt) p_mkt else p_model,
               market_available = has_mkt,
               margin_median = stats::median(d$margin), total_median = stats::median(d$total),
               stringsAsFactors = FALSE)
  }))
  quality <- list(injury = list(status = "full", missing_seasons = character()),
                  weather = list(status = "partial_fallback", fallback_games = "2024_15_BAL_NYG"),
                  market = list(status = "partial", missing_games = SF_NO_MARKET),
                  calibration = list(method = "none", leakage_free = FALSE))
  list(final = final, sims = sims, schedule = schedule, quality = quality)
}

sf_write <- function(out_root = file.path("contracts", "fixtures", "bundles")) {
  i <- sf_inputs()
  # The kickoffs are in 2024, so the invented prices are captured before the first of them
  props <- sf_props(list(list(id = "2024_15_LA_SF", away = "LA", home = "SF"), list(id = "2024_15_BAL_NYG", away = "BAL", home = "NYG")),
                    as.POSIXct("2024-12-12 18:00:00", tz = "UTC"))
  tab <- pf_tables()
  set.seed(11)
  curve <- pe_points_curve(tab, seq(-0.6, 0.6, length.out = 5), n = 300L)
  play <- function(id, away, home, keep) {
    p <- function(team, role) sprintf("FX-%s-%s", team, role)
    use <- function(team) pf_usage(p(team, "QB"), p(team, "RB"), p(team, "WR"))
    pb_matchup(tab, curve, c(margin = mean(i$sims[[id]]$margin), total = mean(i$sims[[id]]$total)), list(away = use(away), home = use(home)), n = 600L, keep = keep, boxes = SF_TRIALS)
  }
  plays <- list(matchups = list("2024_15_LA_SF" = play("2024_15_LA_SF", "LA", "SF", 6L), "2024_15_BAL_NYG" = play("2024_15_BAL_NYG", "BAL", "NYG", 2L)),
                names = data.frame(player_id = character(), full_name = character(), position = character()))
  write_sim_bundle(i$final, i$sims, i$schedule, i$quality, season = 2024L, week = 15L, seed = NULL,
                   n_sims = SF_N, out_root = out_root, now = SF_NOW, cycle_id = SF_CYCLE, props = props, plays = plays,
                   include_quotes = TRUE)   # invented prices, so CI may write them
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  m <- sf_write(if (length(a)) a[[1]] else file.path("contracts", "fixtures", "bundles"))
  cat(sprintf("fixture %s -> %s (qa ok: %s)\n", substr(m$bundle_sha256, 1, 12), m$dir, m$qa$ok))
  if (!isTRUE(m$qa$ok)) {
    cat(paste(" -", unlist(m$qa$failures)), sep = "\n")
    quit(status = 1)
  }
}
