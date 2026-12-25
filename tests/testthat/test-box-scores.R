# =============================================================================
# Whole simulated games in the weekly bundle: R/box_scores.R, the draws that
# R/correlated_props.R keeps, and the tables R/sim_bundle.R writes from them.
# =============================================================================

library(testthat)
suppressMessages(source(file.path(.test_project_root, "config.R"), local = FALSE))
source(file.path(.test_project_root, "sports", "nfl", "props", "props_config.R"), local = FALSE)
source(file.path(.test_project_root, "R", "correlated_props.R"), local = FALSE)
source(file.path(.test_project_root, "R", "odds", "snapshots.R"), local = FALSE)
source(file.path(.test_project_root, "R", "bundle_writer.R"), local = FALSE)
source(file.path(.test_project_root, "R", "box_scores.R"), local = FALSE)
source(file.path(.test_project_root, "R", "sim_bundle.R"), local = FALSE)

bx_utc <- function(x) as.POSIXct(x, tz = "UTC")
bx_id <- "2024_16_NE_BUF"
bx_run <- function(box_trials, cache = NULL, trials = 3000L) {
  set.seed(5)
  players <- tibble::tibble(
    player_id = c("00-JA", "00-DM", "00-KS"), player_name = c("Josh Allen", "Drake Maye", "Khalil Shakir"),
    position = c("QB", "QB", "WR"), recent_team = c("BUF", "NE", "BUF"), avg_passing_yards = c(300, 220, NA),
    avg_rushing_yards = c(40, 20, NA), avg_receiving_yards = c(0, 0, 55), avg_receptions = c(NA, NA, 5),
    avg_touchdowns = c(0.5, 0.3, 0.3), is_projection = FALSE, is_baseline = FALSE
  )
  schedule <- tibble::tibble(game_id = bx_id, home_team = "BUF", away_team = "NE", week = 16L,
                             gameday = "2024-12-22", gametime = "13:00")
  home <- rpois(trials, 24); away <- rpois(trials, 21)
  sims <- list(list(game_id = bx_id, home_team = "BUF", away_team = "NE", week = 16L, home = home, away = away,
                    total = home + away, margin = home - away))
  names(sims) <- bx_id
  old <- get0("PROP_REQUIRE_MARKET_ODDS", envir = globalenv(), inherits = FALSE)
  assign("PROP_REQUIRE_MARKET_ODDS", FALSE, envir = globalenv())
  on.exit(assign("PROP_REQUIRE_MARKET_ODDS", old, envir = globalenv()), add = TRUE)
  res <- suppressMessages(suppressWarnings(run_correlated_props(
    sims, schedule_data = schedule, prop_types = c("passing", "rushing", "receiving", "receptions", "td"), season = 2024,
    prop_odds_cache = cache, players = players, now = bx_utc("2026-10-13 12:00:00"), box_trials = box_trials
  )))
  list(props = res, sims = sims)
}
bx_cache <- function() tibble::tibble(
  player_id = "00-JA", prop_type = "passing_yards", game_id = bx_id, captured_at = bx_utc("2024-12-22 17:10:00"),
  book = c("draftkings", "fanduel"), line = c(242.5, 239.5), line_over = c(242.5, 239.5), line_under = c(242.5, 239.5),
  over_odds = c(-108, -115), under_odds = c(-112, -105), venue = "book"
)

test_that("keeping draws changes no projection and no random number", {
  plain <- bx_run(0L)$props
  after_plain <- stats::runif(1)
  kept <- bx_run(200L)$props
  after_kept <- stats::runif(1)
  expect_null(attr(plain, "draws"))
  expect_identical(after_plain, after_kept)
  bare <- kept
  attr(bare, "draws") <- NULL
  expect_equal(as.data.frame(bare), as.data.frame(plain))
})

test_that("each kept trial is one game: every player's number comes from the trial that gave the score", {
  r <- bx_run(200L)
  d <- attr(r$props, "draws")
  expect_named(d, bx_id)
  allen <- Filter(function(e) e$player_id == "00-JA" && e$market_id == "passing_yards", d[[bx_id]])
  expect_length(allen, 1)
  expect_length(allen[[1]]$trials, 200)
  # passing yards are drawn with the game total (rho 0.40), so the kept trials keep that link
  total <- (r$sims[[bx_id]]$home + r$sims[[bx_id]]$away)[1:200]
  expect_gt(stats::cor(allen[[1]]$trials, total), 0.2)
})

test_that("the chance at a line is the share of every trial, not of the kept ones", {
  r <- bx_run(200L)
  e <- Filter(function(e) e$player_id == "00-JA" && e$market_id == "passing_yards", attr(r$props, "draws")[[bx_id]])[[1]]
  row <- r$props[r$props$player == "Josh Allen" & r$props$prop_type == "passing_yards", ]
  at <- e$lines[abs(e$lines$line - row$line) < 1e-9, ]
  expect_equal(nrow(at), 1)
  expect_equal(round(at$p_over, 4), row$p_over)
})

test_that("the bundle tables validate against the contract and agree with the draws", {
  r <- bx_run(50L, bx_cache())
  t <- bs_tables(r$props, r$sims, include_quotes = TRUE)
  expect_setequal(names(t), c("players", "markets", "venues", "prop_projections", "prop_line_probs", "sim_samples", "odds_snapshots"))
  for (nm in names(t)) {
    fails <- bw_validate_rows(as.data.frame(t[[nm]]), bw_read_schema(nm, file.path(.test_project_root, "contracts", "schema")), nm)
    expect_identical(fails, character(), info = nm)
  }
  s <- t$sim_samples
  expect_equal(nrow(s), 50)
  expect_equal(s$home_score, r$sims[[bx_id]]$home[1:50])
  expect_equal(s$away_score, r$sims[[bx_id]]$away[1:50])
  e <- Filter(function(e) e$player_id == "00-JA" && e$market_id == "passing_yards", attr(r$props, "draws")[[bx_id]])[[1]]
  expect_equal(vapply(s$stats, function(x) x[["00-JA"]][["passing_yards"]], 0), round(e$trials))
  # each side of a quote is a row, with the capture time both sides share (writer contract K3)
  expect_equal(nrow(t$odds_snapshots), 4)
  expect_setequal(t$odds_snapshots$side, c("over", "under"))
  expect_length(unique(t$odds_snapshots$captured_at), 1)
  # every quoted line has a chance, so the desk never prices a quote off another line
  quoted <- unique(t$odds_snapshots[, c("player_id", "market_id", "line")])
  key <- function(d) paste(d$player_id, d$market_id, d$line)
  expect_true(all(key(quoted) %in% key(t$prop_line_probs)))
})

test_that("prices stay out of a bundle written in CI, whose artifacts are public", {
  expect_false(bs_quotes_allowed(ci = "true"))
  expect_true(bs_quotes_allowed(ci = ""))
  r <- bx_run(10L, bx_cache())
  t <- bs_tables(r$props, r$sims, include_quotes = FALSE)
  expect_false("odds_snapshots" %in% names(t))
  expect_false("venues" %in% names(t))
  # nor the books' other lines: one chance per projection, at its own line
  expect_equal(nrow(t$prop_line_probs), nrow(t$prop_projections))
  expect_gt(nrow(bs_tables(r$props, r$sims, include_quotes = TRUE)$prop_line_probs), nrow(t$prop_line_probs))
  expect_false(any(grepl("draftkings|fanduel", jsonlite::toJSON(t, auto_unbox = TRUE), ignore.case = TRUE)))
})

test_that("a run without props, or without kept draws, adds no tables", {
  expect_identical(bs_tables(NULL, list()), list())
  expect_identical(bs_tables(bx_run(0L)$props, list()), list())
})

test_that("a price that is not an American price is left out, never rounded into one", {
  bad <- bx_cache()
  bad$over_odds <- c(-108, 40)
  t <- bs_tables(bx_run(10L, bad)$props, bx_run(10L, bad)$sims, include_quotes = TRUE)
  expect_true(all(abs(t$odds_snapshots$price_american) >= 100))
  expect_false("fanduel" %in% t$odds_snapshots$venue_id[t$odds_snapshots$side == "over"])
})

test_that("write_sim_bundle carries the props, and a props failure is recorded without losing the games", {
  r <- bx_run(20L)
  final <- data.frame(game_id = bx_id, home_p_2w_model = 0.6, home_p_2w_blend = 0.6, home_p_2w_mkt = 0.62, market_available = TRUE,
                      margin_median = 3, total_median = 45, stringsAsFactors = FALSE)
  schedule <- data.frame(game_id = bx_id, season = 2024L, week = 16L, game_type = "REG", gameday = "2024-12-22", gametime = "13:00",
                         home_team = "BUF", away_team = "NE", roof = "outdoors", location = "Home", home_score = NA, away_score = NA,
                         stringsAsFactors = FALSE)
  quality <- list(injury = list(status = "full"), weather = list(status = "full"), market = list(status = "full"),
                  calibration = list(method = "none", leakage_free = FALSE))
  write <- function(props) write_sim_bundle(
    final, r$sims, schedule, quality, season = 2024L, week = 16L, seed = 1L, n_sims = 3000L, out_root = withr::local_tempdir(.local_envir = parent.frame()),
    now = bx_utc("2026-10-13 12:00:00"), git = list(code_git_sha = strrep("a", 40), code_dirty = FALSE), cycle_id = "t-props",
    teams_csv = file.path(.test_project_root, "data", "reference", "teams.csv"),
    contracts_dir = file.path(.test_project_root, "contracts", "schema"), renv_lock = file.path(.test_project_root, "renv.lock"), props = props
  )
  m <- write(r$props)
  files <- vapply(m$files, `[[`, "", "name")
  expect_true(all(c("players.json", "sim_samples.json", "prop_line_probs.json") %in% files))
  expect_identical(length(m$qa$failures), 0L)
  expect_true(m$qa$ok)

  broken <- r$props
  attr(broken, "draws")[[bx_id]][[1]]$trials <- NULL
  b <- write(broken)
  expect_false(b$qa$ok)
  expect_match(paste(unlist(b$qa$failures), collapse = " "), "player props:")
  expect_true("game_predictions.json" %in% vapply(b$files, `[[`, "", "name"))
})

test_that("a book outside the known list keeps the name the feed gave it", {
  q <- data.frame(player_id = "p1", prop_type = "receiving_yards", game_id = "g1", captured_at = as.POSIXct("2026-09-27 10:00:00", tz = "UTC"),
                  book = c("Corner Book 7", "DraftKings"), line = 39.5, over_odds = -110, under_odds = -110, stringsAsFactors = FALSE)
  rows <- bs_quote_rows(q, "g1", "p1")
  names <- bs_venues(rows)
  expect_equal(names$venue_id, c("corner_book_7", "draftkings"))
  expect_equal(names$display_name, c("Corner Book 7", "DraftKings"))
})
