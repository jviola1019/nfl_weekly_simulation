# =============================================================================
# FILE: backtest/play/measures.R
# PURPOSE: The realism measures, defined once and read off real and simulated games alike.
#          Input is a snap table with the columns of pp_frame() (R/play_pool.R).
#          Every measure is a ratio of two per-game sums, so a bootstrap only reweights games.
# =============================================================================

# name = c(numerator, denominator, scale); the per-game sums come from pm_game_sums()
PM_MEASURES <- list(
  plays_per_team        = c("plays", "teams", 1),
  yards_per_play        = c("yards", "plays", 1),
  drives_per_team       = c("drives", "teams", 1),
  plays_per_drive       = c("plays", "drives", 1),
  pass_share            = c("passes", "plays", 100),
  completion_rate       = c("completions", "attempts", 100),
  sack_rate             = c("sacks", "passes", 100),
  interception_rate     = c("interceptions", "attempts", 100),
  explosive_share       = c("explosive", "plays", 100),
  third_down_rate       = c("third_made", "third", 100),
  fourth_tries_per_team = c("fourth_go", "teams", 1),
  fourth_down_rate      = c("fourth_made", "fourth_go", 100),
  fg_tries_per_team     = c("fg_tries", "teams", 1),
  scoring_drive_share   = c("scoring", "drives", 100),
  touchdown_drive_share = c("touchdowns", "drives", 100),
  turnover_drive_share  = c("turnovers", "drives", 100),
  downs_drive_share     = c("downs", "drives", 100),
  punt_drive_share      = c("punts", "drives", 100),
  kneels_per_game       = c("kneels", "games", 1),
  points_per_game       = c("points", "games", 1),
  q1_points_share       = c("points_q1", "points", 100),
  q2_points_share       = c("points_q2", "points", 100),
  q3_points_share       = c("points_q3", "points", 100),
  q4_points_share       = c("points_q4", "points", 100)
)

#' Per-game sums for every measure
#' @param f Snap table (columns game, cls, yards, dn, dist, first, kind, sack, complete, int)
#' @param points Matrix games x 4: both teams' points in each quarter (overtime counts in the 4th), rownames = game
pm_game_sums <- function(f, points) {
  ids <- rownames(points)
  g <- match(f$game, ids)
  if (anyNA(g)) stop("pm_game_sums: a snap belongs to a game without points", call. = FALSE)
  sum_by <- function(x) as.numeric(rowsum(as.numeric(x), factor(g, levels = seq_along(ids)), reorder = TRUE)[, 1])
  count <- function(x) tabulate(g[x], length(ids))
  play <- f$cls %in% c("run", "pass")
  pass <- f$cls == "pass"
  att <- pass & !f$sack & !f$scramble
  ends <- f$kind != 0L
  made <- f$first | f$kind == 1L
  out <- cbind(
    games = rep(1, length(ids)), teams = rep(2, length(ids)), plays = count(play), yards = sum_by(ifelse(play, f$yards, 0)), drives = count(ends),
    passes = count(pass), attempts = count(att), completions = count(att & f$complete), sacks = count(pass & f$sack), interceptions = count(att & f$int),
    explosive = count(play & f$yards >= 20), third = count(play & f$dn == 3L), third_made = count(play & f$dn == 3L & made),
    fourth_go = count(play & f$dn == 4L), fourth_made = count(play & f$dn == 4L & made), fg_tries = count(f$cls == "fg"),
    scoring = count(f$kind %in% 1:2), touchdowns = count(f$kind == 1L), turnovers = count(f$kind %in% c(5L, 7L)), downs = count(f$kind == 6L), punts = count(f$kind == 4L),
    kneels = count(f$cls == "kneel"), points = rowSums(points), points_q1 = points[, 1], points_q2 = points[, 2], points_q3 = points[, 3], points_q4 = points[, 4])
  rownames(out) <- ids
  out
}

#' Measures from (weighted) per-game sums
pm_values <- function(sums, w = rep(1, nrow(sums))) {
  total <- colSums(sums * w)
  vapply(PM_MEASURES, function(m) total[[m[1]]] / total[[m[2]]] * as.numeric(m[3]), numeric(1))
}

#' Bootstrap over games of the simulated-minus-real gap. `sim` and `real` hold the same games in the same
#' order, and a resampled game brings both of its rows.
pm_gap_boot <- function(sim, real, B = 2000L, seed = 20261225L) {
  stopifnot(identical(rownames(sim), rownames(real)))
  set.seed(seed)
  n <- nrow(real)
  t(replicate(B, {
    w <- tabulate(sample.int(n, n, replace = TRUE), n)
    pm_values(sim, w) - pm_values(real, w)
  }))
}

#' Real quarter points per game, both teams together
pm_quarter_points <- function(pbp) {
  d <- as.data.frame(pbp)[c("game_id", "season_type", "play_id", "qtr", "total_home_score", "total_away_score")]
  d <- d[d$season_type == "REG" & !is.na(d$qtr) & !is.na(d$total_home_score), ]
  q <- pmin(d$qtr, 4)
  end <- function(x) {
    m <- tapply(x, list(d$game_id, factor(q, 1:4)), max)
    m <- t(apply(m, 1, cummax))
    m - cbind(0, m[, 1:3])
  }
  list(home = end(d$total_home_score), away = end(d$total_away_score))
}
