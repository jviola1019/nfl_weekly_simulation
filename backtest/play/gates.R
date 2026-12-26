# =============================================================================
# FILE: backtest/play/gates.R
# PURPOSE: The seven gates of nfl_play_realism_v1. Each function takes data and returns
#          one data.frame row per check: gate, check, value, low, high, limit, pass.
#          Protocol: reports/2026-12-25/play-realism-v1/PROTOCOL.md
# =============================================================================

pg_row <- function(gate, check, value, limit, pass, low = NA_real_, high = NA_real_) {
  data.frame(gate = gate, check = check, value = value, low = low, high = high, limit = as.character(limit), pass = as.logical(pass), stringsAsFactors = FALSE, row.names = NULL)
}

#' Gate 1: the books balance in every simulated game. Returns the number of violations of each rule.
#' The ledger is kept by the engine as scores happen; the snaps are what the reader sees. They must agree.
pg_integrity_counts <- function(run) {
  s <- run$snaps[order(run$snaps$game), ]
  n <- nrow(s)
  g <- nrow(run$points)
  same <- c(s$game[-1] == s$game[-n] & s$half[-1] == s$half[-n], FALSE)
  nxt <- c(seq_len(n)[-1], n)
  L <- run$ledger
  seen <- function(k) tabulate(s$game[s$kind == k], g)
  c(points_match_scoring_plays = sum(rowSums(run$points) != 6 * (L[, "touchdown"] + L[, "defense_td"] + L[, "return_td"]) + 3 * L[, "field_goal"] + 2 * L[, "safety"] + L[, "try_points"]),
    scoring_plays_are_all_shown = sum(seen(1L) != L[, "touchdown"] | seen(2L) != L[, "field_goal"] | seen(7L) != L[, "defense_td"] | seen(8L) != L[, "safety"]),
    score_falls = sum(same & s$away[nxt] + s$home[nxt] < s$away + s$home),
    clock_backwards = sum(same & s$clock[nxt] > s$clock),
    fifth_down = sum(!(s$dn %in% 1:4)),
    ball_off_field = sum(s$yl < 1 | s$yl > 99 | s$yards > s$yl),
    distance = sum(s$dist < 1 | s$dist > s$yl),
    timeouts = sum(s$to_off < 0 | s$to_off > 3 | s$to_def < 0 | s$to_def > 3))
}

#' Gate 1, box scores: in how many team-games do the catches given out not add up to the team's passing yards?
#' Catches are counted by who caught them, passing yards by who threw. A sack or a scramble is neither.
pg_box_errors <- function(s) {
  team <- factor(paste(s$sim, s$off))
  total <- function(use) vapply(split(ifelse(use, s$yards, 0), team), sum, numeric(1))
  caught <- s$cls == "pass" & s$complete
  thrown <- s$cls == "pass" & !s$sack & !s$scramble & !is.na(s$passer)
  sum(total(caught) != total(thrown))
}

#' Gates 2 (drift) and 3, and the quarter shares of gate 4
pg_rates <- function(sims, raw, real, cfg) {
  margin <- unlist(cfg$gates$rates)
  boot <- pm_gap_boot(sims, real, cfg$bootstrap$B, cfg$bootstrap$seed)
  ci <- apply(boot, 2, stats::quantile, c(0.05, 0.95), names = FALSE)
  gap <- pm_values(sims) - pm_values(real)
  q <- paste0("q", 1:4, "_points_share")
  lim <- c(margin, stats::setNames(rep(cfg$gates$quarters$share_margin, 4), q))
  m <- names(lim)
  rates <- pg_row(ifelse(m %in% q, 4L, 3L), m, gap[m], lim, ci[1, m] > -lim & ci[2, m] < lim, ci[1, m], ci[2, m])
  moved <- pm_values(sims) - pm_values(raw)
  k <- names(margin)
  drift <- pg_row(2L, paste0("drift_", k), moved[k], cfg$gates$weighting$max_drift_of_margin * margin, abs(moved[k]) <= cfg$gates$weighting$max_drift_of_margin * margin)
  rbind(drift, rates)
}

#' Ranked probability score of integer outcomes. `prob` has one row per case, columns for 0, 1, 2, ...
pg_rps <- function(prob, y) {
  cdf <- t(apply(prob, 1, cumsum))
  rowSums((cdf - outer(y, seq_len(ncol(prob)) - 1, "<="))^2)
}

#' Skill against a baseline, with a 90% interval from resampled games
pg_skill <- function(model, base, game, cfg) {
  g <- rowsum(cbind(model, base), game)
  set.seed(cfg$bootstrap$seed)
  n <- nrow(g)
  b <- replicate(cfg$bootstrap$B, {
    w <- tabulate(sample.int(n, n, replace = TRUE), n)
    1 - sum(g[, 1] * w) / sum(g[, 2] * w)
  })
  c(value = 1 - sum(g[, 1]) / sum(g[, 2]), low = stats::quantile(b, 0.05, names = FALSE), high = stats::quantile(b, 0.95, names = FALSE))
}

#' Gate 5: calibration slope
pg_slope <- function(p, y) {
  l <- stats::qlogis(pmin(0.995, pmax(0.005, p)))
  unname(stats::coef(suppressWarnings(stats::glm(y ~ l, family = stats::quasibinomial())))[2])
}

#' One row per drive, for the classifier and for drive results
pg_drives <- function(s, game) {
  s$g <- game
  n <- nrow(s)
  new <- c(TRUE, s$g[-1] != s$g[-n] | s$half[-1] != s$half[-n] | s$kind[-n] != 0L)
  d <- cumsum(new)
  play <- s$cls %in% c("run", "pass")
  sum_by <- function(x) as.numeric(rowsum(as.numeric(x), d)[, 1])
  first <- which(new)
  last <- c(first[-1] - 1L, n)
  out <- data.frame(game = s$g[first], plays = sum_by(play), yards = sum_by(ifelse(play, s$yards, 0)), seconds = sum_by(s$el), start = s$yl[first],
                    thirds = sum_by(play & s$dn == 3L), lead = s$lead[first], half = s$half[first], clock = s$clock[first],
                    result = c("other", "td", "fg", "miss", "punt", "turnover", "downs", "other", "other", "end")[s$kind[last] + 1L], stringsAsFactors = FALSE)
  out[out$half < 3L & out$plays > 0, ]
}

pg_auc <- function(score, y) {
  r <- rank(score)
  n1 <- sum(y == 1)
  (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * sum(y == 0))
}

#' Gate 7: can a classifier tell simulated drives from real ones? Folds keep a game together.
pg_classifier <- function(sim, real, folds, seed) {
  x <- rbind(cbind(sim, y = 1), cbind(real, y = 0))
  x$q <- factor(ifelse(x$half == 1, ifelse(x$clock > 900, 1, 2), ifelse(x$clock > 900, 3, 4)))
  x$late <- as.integer(x$clock <= 120)
  x$result <- factor(x$result)
  set.seed(seed)
  ids <- unique(x$game)
  f <- sample(rep_len(seq_len(folds), length(ids)))[match(x$game, ids)]
  p <- numeric(nrow(x))
  form <- y ~ result * (plays + yards + seconds + thirds + start) + I(plays^2) + I(yards^2) + I(seconds^2) + I(start^2) + I(seconds / plays) + I(yards / plays) + lead + I(abs(lead)) + q * late
  for (k in seq_len(folds)) {
    m <- suppressWarnings(stats::glm(form, stats::binomial(), x[f != k, ]))
    p[f == k] <- suppressWarnings(stats::predict(m, x[f == k, ]))
  }
  pg_auc(p, x$y)
}
