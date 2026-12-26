# The snap table: every row is a real snap and what it led to. Hand-made plays, no network.
source(file.path("..", "..", "R", "play_pool.R"))
source(file.path("..", "..", "backtest", "play", "measures.R"))

pbp_row <- function(id, type, dn, dist, yl, clock, off = "AA", def = "BB", ...) {
  d <- as.data.frame(as.list(setNames(rep(NA, length(PP_COLS)), PP_COLS)))
  d <- modifyList(d, list(game_id = "G1", season = 2020L, week = 1L, season_type = "REG", home_team = "BB", away_team = "AA", play_id = id, qtr = 1L, down = dn,
                          ydstogo = dist, yardline_100 = yl, half_seconds_remaining = clock, posteam = off, defteam = def, posteam_score = 0, defteam_score = 0,
                          play_type = type, yards_gained = 0, posteam_timeouts_remaining = 3, defteam_timeouts_remaining = 3, epa = 0))
  modifyList(d, list(...))
}
game <- function() do.call(rbind, list(
  pbp_row(1, "run", 1, 10, 75, 1800, yards_gained = 4),
  pbp_row(2, "pass", 2, 6, 71, 1765, yards_gained = 9, complete_pass = 1),
  pbp_row(3, "no_play", 1, 10, 62, 1730),                                   # offside, 5 yards
  pbp_row(4, "run", 1, 5, 57, 1730, yards_gained = 1),
  pbp_row(5, "pass", 2, 4, 56, 1700, interception = 1),
  pbp_row(6, "run", 1, 10, 80, 1690, off = "BB", def = "AA", yards_gained = 80, touchdown = 1, td_team = "BB", td_player_id = "b1", rusher_player_id = "b1"),
  pbp_row(7, "run", 1, 10, 75, 1680, yards_gained = 0)
))

test_that("a snap records the ball, the clock and the chains", {
  f <- pp_frame(game())
  expect_equal(nrow(f), 7L)
  expect_equal(f$adv[1:4], c(4L, 9L, 5L, 1L))
  expect_equal(f$el[1:3], c(35, 35, 0))
  expect_equal(f$first[1:4], c(FALSE, TRUE, FALSE, FALSE))
  expect_equal(f$again, c(FALSE, FALSE, TRUE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(f$kind[5:6], unname(PP_KINDS[c("turnover", "touchdown")]))
  expect_equal(f$next_yl[5], 80)
  expect_equal(f$scorer[6], "b1")
})

test_that("a row out of order in the source is marked, not used", {
  g <- game()
  g$half_seconds_remaining[3] <- 1790
  expect_equal(which(!pp_frame(g)$usable), 2L)
})

test_that("a missing column is named", {
  g <- game()
  g$epa <- NULL
  expect_error(pp_frame(g), "missing epa")
})

test_that("measures count the same things for real and simulated snaps", {
  f <- pp_frame(game())
  f$game <- f$game_id
  points <- matrix(c(7, 0, 0, 0), 1, dimnames = list("G1", NULL))
  s <- pm_game_sums(f, points)
  expect_equal(unname(s[1, c("plays", "drives", "turnovers", "touchdowns", "attempts", "completions")]), c(6, 3, 1, 1, 2, 1))
  v <- pm_values(s)
  expect_equal(v[["yards_per_play"]], (4 + 9 + 1 + 0 + 80 + 0) / 6)
  expect_equal(v[["points_per_game"]], 7)
  gap <- pm_gap_boot(s, s, B = 5)[, is.finite(v)]   # a measure with nothing to count is NaN here
  expect_true(all(gap == 0))
})
