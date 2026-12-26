# The weekly run's simulated games: which seasons they draw from, and what happens when something is missing.
# Invented snaps only (scripts/play_fixture.R); the loader is a stand-in, so nothing is downloaded.
root <- file.path("..", "..")
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "R/play_bundle.R", "R/play_week.R", "scripts/play_fixture.R")) source(file.path(root, f), local = FALSE)

pw_asked <- new.env()
pw_stub <- function(kicks_now = 400L) function(y, before = Inf) {
  pw_asked$seasons <- c(pw_asked$seasons, y)
  p <- pf_pool(6000L, seed = y %% 100)
  p$season <- y
  p$game_id <- sprintf("%d_G%d", y, seq_len(nrow(p)) %% 20)
  k <- pf_kicks(); k <- k[rep(seq_len(nrow(k)), length.out = kicks_now), ]
  k$season <- y; k$week <- rep(1:12, length.out = nrow(k)); k$start <- if (y == 2026L) 65 else 75
  t <- pf_tries(); t$season <- y
  p <- p[p$week < before, ]; k <- k[k$week < before, ]
  list(plays = p, kicks = k, tries = t, lines = data.frame(game_id = unique(p$game_id), spread_line = 2, total_line = 44))
}
pw_games <- data.frame(game_id = c("2026_09_AA_HH", "2026_09_HH_AA"), away_team = c("AA", "HH"), home_team = c("HH", "AA"), stringsAsFactors = FALSE)
set.seed(3)
pw_sims <- list("2026_09_AA_HH" = list(margin = rnorm(500, 3, 13), total = rnorm(500, 44, 12)), "2026_09_HH_AA" = list(margin = rnorm(500, -2, 13), total = rnorm(500, 41, 12)))
pw_who <- function(season) data.frame(player_id = c("qb", "w1"), full_name = c("Fixture Passer", "Fixture Wideout"), position = c("QB", "WR"), stringsAsFactors = FALSE)
pw_go <- function(..., season = 2026L, week = 9L, load = pw_stub(), names = pw_who) {
  pw_asked$seasons <- NULL
  suppressMessages(pw_run(pw_games, pw_sims, season, week, seed = 7L, load = load, names = names, n = 200L, curve_n = 60L, ...))
}

test_that("the pool is the four latest open seasons before this one, never the sealed 2025", {
  expect_equal(pw_seasons(2026L), 2021:2024)
  expect_equal(pw_seasons(2024L), 2020:2023)
  expect_equal(pw_seasons(2027L), c(2022:2024, 2026L))
  pw_go()
  expect_setequal(pw_asked$seasons, c(2021:2024, 2026L))
})

test_that("kickoffs come from this season's rules once there are enough, else from the newest season before it", {
  old <- rbind(pw_stub()(2023L)$kicks, pw_stub()(2024L)$kicks)
  expect_true(all(pw_kicks(old, pw_stub(400L)(2026L)$kicks)$season == 2026L))
  expect_true(all(pw_kicks(old, pw_stub(120L)(2026L)$kicks)$season == 2024L))
  expect_true(all(pw_kicks(old, NULL)$season == 2024L))
})

test_that("the season being played is read only up to the week before", {
  raw <- function(seasons) {
    d <- as.data.frame(as.list(setNames(rep(NA, length(PW_COLS)), PW_COLS)))
    d <- d[rep(1L, 6L), ]
    d$game_id <- rep(c("2026_01_AA_HH", "2026_02_AA_HH", "2026_03_AA_HH"), each = 2L); d$week <- rep(1:3, each = 2L)
    d$season <- 2026L; d$season_type <- "REG"; d$home_team <- "HH"; d$away_team <- "AA"; d$play_id <- 1:6; d$qtr <- 1L; d$down <- 1L; d$ydstogo <- 10L
    d$yardline_100 <- 75L; d$half_seconds_remaining <- c(1800L, 1770L); d$posteam <- "AA"; d$defteam <- "HH"; d$posteam_score <- d$defteam_score <- 0; d$play_type <- "run"
    d$yards_gained <- 3; d$posteam_timeouts_remaining <- d$defteam_timeouts_remaining <- 3; d$epa <- 0; d$spread_line <- 1; d$total_line <- 44
    d
  }
  r <- pw_load(2026L, before = 3L, load = raw)
  expect_setequal(r$plays$week, 1:2)
  expect_equal(nrow(r$lines), 2L)
  expect_null(pw_load(2026L, before = 1L, load = raw))
  expect_error(pw_load(2026L, load = function(seasons) raw()[0, ]), "2026: no rows")
  expect_error(pw_load(2026L, load = function(seasons) raw()[setdiff(PW_COLS, "total_line")]), "missing total_line")
})

test_that("a week's games come back with names, and the caller's random numbers are untouched", {
  set.seed(99); a <- runif(1)
  set.seed(99); r <- pw_go(); b <- runif(1)
  expect_identical(a, b)
  expect_setequal(names(r$matchups), pw_games$game_id)
  expect_identical(r$status, "ok")
  expect_true(all(c("player_id", "full_name", "position") %in% names(r$names)))
  s <- r$matchups[["2026_09_AA_HH"]]$summary
  expect_false(is.null(s$scorers))
})

test_that("the same seed gives the same games", {
  expect_identical(pw_go()$matchups[[1]]$games[[1]], pw_go()$matchups[[1]]$games[[1]])
})

test_that("a failed download is reported, not hidden and not fatal", {
  r <- pw_go(load = function(y, before = Inf) stop("HTTP 503"))
  expect_identical(r$status, "failed")
  expect_match(r$detail, "HTTP 503")
  expect_length(r$matchups, 0L)
})

test_that("one bad game is named and the others stand", {
  sims <- pw_sims; sims[[2]]$margin <- rep(80, 500)
  pw_asked$seasons <- NULL
  r <- suppressMessages(pw_run(pw_games, sims, 2026L, 9L, seed = 7L, load = pw_stub(), names = pw_who, n = 200L, curve_n = 60L))
  expect_identical(names(r$matchups), "2026_09_AA_HH")
  expect_identical(r$status, "stale")
  expect_match(r$detail, "2026_09_HH_AA")
})

test_that("the bundle says how the simulated plays went, and a failure there leaves the run publishable", {
  for (f in c("R/bundle_writer.R", "R/box_scores.R", "R/sim_bundle.R")) source(file.path(root, f), local = FALSE)
  schedule <- data.frame(game_id = "2024_15_LA_SF", season = 2024L, week = 15L, game_type = "REG", gameday = "2024-12-12", gametime = "20:15", home_team = "SF", away_team = "LA",
                         roof = "outdoors", location = "Home", home_score = NA, away_score = NA, stringsAsFactors = FALSE)
  final <- data.frame(game_id = schedule$game_id, home_p_2w_model = 0.6, home_p_2w_blend = 0.6, home_p_2w_mkt = 0.6, market_available = TRUE, margin_median = 3, total_median = 45)
  quality <- list(injury = list(status = "full"), weather = list(status = "full"), market = list(status = "full"), calibration = list(method = "none", leakage_free = FALSE))
  write <- function(plays) {
    m <- write_sim_bundle(final, setNames(list(list(margin = round(rnorm(500, 3, 13)), total = pmax(3, round(rnorm(500, 45, 12))))), schedule$game_id), schedule, quality, season = 2024L, week = 15L, seed = 1L, n_sims = 500L,
                          out_root = withr::local_tempdir(.local_envir = parent.frame()), git = list(code_git_sha = strrep("a", 40), code_dirty = FALSE), cycle_id = "t-plays", shrinkage = 0.6,
                          teams_csv = file.path(root, "data", "reference", "teams.csv"), contracts_dir = file.path(root, "contracts", "schema"), renv_lock = file.path(root, "renv.lock"), plays = plays)
    list(m = m, status = jsonlite::fromJSON(file.path(m$dir, "source_status.json")))
  }
  none <- write(NULL)
  expect_false("simulated_plays" %in% none$status$source)
  failed <- write(pw_go(load = function(y, before = Inf) stop("HTTP 503")))
  expect_equal(as.character(unlist(failed$m$qa$failures)), character())
  row <- failed$status[failed$status$source == "simulated_plays", ]
  expect_identical(row$status, "failed")
  expect_match(row$detail, "HTTP 503")
  expect_true(is.na(row$last_success_utc) || is.null(row$last_success_utc))
})

test_that("week 1 has no recent plays: games without names, and no roster is needed", {
  r <- pw_go(week = 1L)
  expect_null(r$matchups[[1]]$summary$scorers)
  expect_length(r$matchups[[1]]$games, PB_KEEP)
})
