# The bundle's simulated games and their summaries. Invented snaps only (scripts/play_fixture.R).
root <- file.path("..", "..")
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "R/play_bundle.R", "scripts/play_fixture.R")) source(file.path(root, f), local = FALSE)

pb_tab <- pf_tables()
set.seed(11)
pb_curve <- pe_points_curve(pb_tab, seq(-0.4, 0.5, length.out = 7), n = 400L)
pb_total <- 44
pb_one <- local({
  set.seed(5)
  pb_matchup(pb_tab, pb_curve, c(margin = 3, total = pb_total), list(away = pf_usage("aqb", "arb", "awr"), home = pf_usage("hqb", "hrb", "hwr")), n = 600L, keep = 6L, boxes = 40L)
})

test_that("a kept game's plays end at its score, and every play has the 14 values the contract names", {
  for (g in pb_one$games) {
    expect_true(all(lengths(g$plays) == 14L))
    last <- g$plays[[length(g$plays)]]
    expect_equal(c(last[[13]], last[[14]]), c(g$away_score, g$home_score))
    away <- vapply(g$plays, function(p) as.numeric(p[[13]]), 0); home <- vapply(g$plays, function(p) as.numeric(p[[14]]), 0)
    expect_true(all(diff(away) >= 0) && all(diff(home) >= 0))
  }
})

test_that("a missing name is written as null, not as an empty object", {
  json <- jsonlite::toJSON(pb_one$games[[1]]$plays, auto_unbox = TRUE, na = "null", null = "null")
  expect_false(grepl("{}", json, fixed = TRUE))
  expect_true(grepl("null", json, fixed = TRUE))
})

test_that("a box score adds up snap by snap: a sack is not a pass, and an unnamed catch counts for the passer only", {
  g <- data.frame(cls = c("pass", "pass", "pass", "pass", "run"), sack = c(FALSE, FALSE, TRUE, FALSE, FALSE), complete = c(TRUE, TRUE, FALSE, FALSE, FALSE), yards = c(10L, 7L, -6L, 0L, 4L),
                  kind = c(0L, 0L, 0L, 0L, 1L), player = c("w1", NA, NA, "w1", "r1"), passer = c("q", "q", "q", "q", NA), stringsAsFactors = FALSE)
  b <- pb_box(g)
  expect_equal(b$q$passing_yards[[1]], 17)
  expect_equal(c(b$w1$receptions[[1]], b$w1$receiving_yards[[1]]), c(1, 10))
  expect_equal(c(b$r1$rushing_yards[[1]], b$r1$anytime_td[[1]]), c(4, 1))
})

test_that("a safety is not counted as a turnover", {
  s <- data.frame(sim = c(1L, 1L, 1L), off = c(1L, 1L, 2L), kind = c(5L, 8L, 1L))
  d <- pb_drives(s, 1)
  expect_equal(d$away$turnover, 1)
  expect_equal(sum(unlist(d$away)), 1)
  expect_equal(d$home$touchdown, 1)
})

test_that("touchdowns in a box score fit the final score", {
  for (b in pb_one$boxes) for (side in c("a", "h")) {
    s <- b$stats[startsWith(names(b$stats), side)]
    get <- function(m) sum(vapply(s, function(p) as.numeric(if (is.null(p[[m]])) 0 else p[[m]]), 0))
    points <- if (side == "a") b$away_score else b$home_score
    expect_lte(6 * get("anytime_td"), points)
  }
})

test_that("the summary's chances are chances, and its quarters add up to its halves", {
  s <- pb_one$summary
  p <- do.call(rbind, lapply(s$periods, function(x) data.frame(id = x$id, away = x$away, home = x$home, all = x$away_ahead + x$level + x$home_ahead)))
  expect_equal(p$all, rep(1, nrow(p)), tolerance = 0.002)
  expect_equal(sum(p$away[p$id %in% c("q1", "q2")]), p$away[p$id == "h1"], tolerance = 0.03)
  expect_equal(sum(p$home[p$id %in% c("h1", "h2")]) - sum(p$away[p$id %in% c("h1", "h2")]), 3, tolerance = 0.1)
  first <- sum(vapply(s$scorers$players, `[[`, 0, "first")) + s$scorers$first_other + s$scorers$none
  expect_equal(first, 1, tolerance = 0.005)
  expect_true(all(vapply(s$holds, function(x) is.null(x) || (x >= 0 && x <= 1), NA)))
  expect_identical(s$status, "unvalidated")
})

test_that("a matchup with no recent plays keeps its games and names nobody", {
  set.seed(6)
  m <- pb_matchup(pb_tab, pb_curve, c(margin = -4, total = pb_total), NULL, n = 300L, keep = 3L, boxes = 10L)
  expect_null(m$boxes)
  expect_null(m$summary$scorers)
  t <- pb_tables(list(G1 = m), data.frame(player_id = character(), full_name = character(), position = character()))
  expect_setequal(names(t), c("sim_games", "play_summaries"))
})

test_that("bundle rows name every player once and keep other games' box scores", {
  names <- data.frame(player_id = c("aqb", "arb", "awr", "hqb", "hrb"), full_name = paste("Fixture", 1:5), position = "QB", stringsAsFactors = FALSE)
  old <- list(players = data.frame(player_id = "aqb", full_name = "Kept Name", position = "QB", stringsAsFactors = FALSE),
              sim_samples = data.frame(game_id = c("G1", "G2"), sim_no = 1L, home_score = 1L, away_score = 2L, stats = I(list(list(), list())), stringsAsFactors = FALSE))
  t <- pb_tables(list(G1 = pb_one), names, old)
  expect_false(anyDuplicated(t$players$player_id) > 0)
  expect_false(anyNA(t$players$player_id))
  expect_identical(t$players$full_name[t$players$player_id == "aqb"], "Kept Name")
  expect_identical(t$players$full_name[t$players$player_id == "hwr"], "Unnamed player")
  expect_equal(sum(t$sim_samples$game_id == "G2"), 1L)
  expect_equal(sum(t$sim_samples$game_id == "G1"), 40L)
  expect_equal(nrow(t$sim_games), 6L)
})

test_that("a target no simulated game is near stops, instead of leaning on a few games", {
  set.seed(7)
  expect_error(pb_matchup(pb_tab, pb_curve, c(margin = 45, total = 60), NULL, n = 200L), "too far")
})
