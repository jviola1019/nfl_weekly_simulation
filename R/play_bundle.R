# =============================================================================
# FILE: R/play_bundle.R
# PURPOSE: Play-by-play output for the weekly bundle (contracts/schema/):
#   sim_games       a few whole simulated games per matchup, every snap, for the replay
#   play_summaries  one row per matchup: quarter and half scoring, first touchdown, drive
#                   results, how long a lead lasts, and the home team's chance from any
#                   score and time
# The plays come from R/play_engine.R. The game model still sets the win chance, spread and
# total: each matchup's games are weighted to that model's average margin and total.
#
# Nothing here is a price or a pick. The realism test (reports/2026-12-25/play-realism-v1)
# covers whether the plays look like football, not whether a player's number is right.
# Needs R/play_pool.R, R/play_engine.R and R/play_players.R.
# =============================================================================

PB_ENGINE <- "nfl_play_engine_v1"
PB_SIMS <- 2000L
PB_KEEP <- 24L
PB_BOXES <- 400L                # box scores for the desk's wall of simulations
PB_LIVE_SECONDS <- c(3600L, 3300L, 3000L, 2700L, 2400L, 2100L, 1800L, 1500L, 1200L, 900L, 720L, 600L, 480L, 360L, 240L, 180L, 120L, 60L, 30L)
PB_PERIODS <- list(q1 = 1L, q2 = 2L, q3 = 3L, q4 = 4L, h1 = 1:2, h2 = 3:4)

pb_num <- function(x, digits = 4) round(as.numeric(x), digits)

#' Weighted median of whole numbers
pb_median <- function(x, w) {
  o <- order(x)
  x[o][which(cumsum(w[o]) >= sum(w) / 2)[1]]
}

#' Quarter and half scoring: average points, who is ahead, and the middle margin and total
pb_periods <- function(points, w) {
  lapply(names(PB_PERIODS), function(p) {
    q <- PB_PERIODS[[p]]
    a <- rowSums(points[, q, drop = FALSE])
    h <- rowSums(points[, 4L + q, drop = FALSE])
    list(id = p, away = pb_num(sum(w * a), 2), home = pb_num(sum(w * h), 2), away_ahead = pb_num(sum(w * (a > h))), level = pb_num(sum(w * (a == h))), home_ahead = pb_num(sum(w * (h > a))),
         margin = pb_median(h - a, w), total = pb_median(h + a, w))
  })
}

#' How each side's possessions end, per game
pb_drives <- function(snaps, w) {
  ends <- snaps[snaps$kind != 0L, ]
  # A safety is none of these results, so it is left out
  name <- c("end_of_half", "touchdown", "field_goal", "missed_field_goal", "punt", "turnover", "downs", "turnover", NA, "end_of_half")[ends$kind + 1L]
  one <- function(side) {
    i <- ends$off == side
    v <- tapply(w[ends$sim[i]], factor(name[i], c("touchdown", "field_goal", "missed_field_goal", "punt", "turnover", "downs", "end_of_half")), sum, default = 0)
    as.list(pb_num(v, 3)) |> stats::setNames(names(v))
  }
  list(away = one(1L), home = one(2L))
}

#' The home team's chance to win from a score, a time and who has the ball, as one small curve per moment:
#' plogis(a + b * home lead + c * ball), ball +1 when the home team has it and -1 when it does not.
#' Fitted to the simulated games themselves, so it is this matchup's own answer.
pb_live <- function(snaps, points, w) {
  s <- snaps[snaps$half < 3L, ]
  left <- s$clock + ifelse(s$half == 1L, 1800, 0)
  won <- rowSums(points[, 5:8]) - rowSums(points[, 1:4])
  y <- (won > 0) + 0.5 * (won == 0)
  o <- order(s$sim, -left)
  s <- s[o, ]; left <- left[o]
  rows <- lapply(PB_LIVE_SECONDS, function(t) {
    # the first snap at or after this moment in each game
    i <- which(left <= t & left > t - 240)
    i <- i[!duplicated(s$sim[i])]
    if (length(i) < 200L) return(NULL)
    d <- data.frame(y = y[s$sim[i]], m = s$home[i] - s$away[i], ball = ifelse(s$off[i] == 2L, 1, -1), w = w[s$sim[i]] * length(w))
    # one pseudo-game each way at a three-score lead keeps the curve finite late in games
    d <- rbind(d, data.frame(y = c(1, 0), m = c(25, -25), ball = 0, w = 1))
    f <- if (stats::sd(d$m) < 0.5) c(stats::qlogis(min(0.99, max(0.01, sum(d$y * d$w) / sum(d$w)))), 0, 0) else unname(stats::coef(suppressWarnings(stats::glm(y ~ m + ball, stats::quasibinomial(), d, weights = w))))
    f[is.na(f)] <- 0
    list(left = t, a = pb_num(f[1]), b = pb_num(f[2]), c = pb_num(f[3]))
  })
  rows[!vapply(rows, is.null, logical(1))]
}

#' How often the side ahead after a quarter goes on to win
pb_holds <- function(points, w) {
  final <- rowSums(points[, 5:8]) - rowSums(points[, 1:4])
  one <- function(q) {
    lead <- rowSums(points[, 4L + seq_len(q), drop = FALSE]) - rowSums(points[, seq_len(q), drop = FALSE])
    i <- lead != 0
    if (!any(i)) return(NA_real_)
    sum(w[i] * (sign(lead[i]) == sign(final[i]))) / sum(w[i])
  }
  list(q1 = pb_num(one(1)), q2 = pb_num(one(2)), q3 = pb_num(one(3)))
}

# Which side each player scored for
own_side <- function(td, ids) td$off[match(ids, ifelse(td$kind == 1L, td$player, NA))]

#' First and anytime touchdown chances from the named snaps
pb_scorers <- function(snaps, w) {
  td <- snaps[snaps$kind %in% c(1L, 7L), ]
  td <- td[order(td$sim, td$order), ]
  first <- td[!duplicated(td$sim), ]
  who <- ifelse(first$kind == 1L & !is.na(first$player), first$player, "other")
  p1 <- tapply(w[first$sim], who, sum)
  own <- unique(td[td$kind == 1L & !is.na(td$player), c("sim", "player")])
  pa <- tapply(w[own$sim], own$player, sum)
  ids <- names(sort(pa, decreasing = TRUE))
  side <- c("away", "home")[own_side(td, ids)]
  list(players = lapply(seq_along(ids), function(k) list(player_id = ids[k], side = side[k], first = pb_num(if (ids[k] %in% names(p1)) p1[[ids[k]]] else 0), anytime = pb_num(pa[[ids[k]]]))),
       first_other = pb_num(if ("other" %in% names(p1)) p1[["other"]] else 0), none = pb_num(1 - sum(w[first$sim])))
}

#' A game's snaps as short rows: quarter, seconds left in it, ball (0 away, 1 home), down, distance, yards to the end zone,
#' class, yards, outcome, player, passer, complete, and the score after the play
pb_plays <- function(g, points) {
  n <- nrow(g)
  after_a <- c(g$away[-1], sum(points[1:4]))
  after_h <- c(g$home[-1], sum(points[5:8]))
  q <- ifelse(g$half == 1L, ifelse(g$clock > 900, 1L, 2L), ifelse(g$half == 2L, ifelse(g$clock > 900, 3L, 4L), 5L))
  sec <- ifelse(g$half < 3L & g$clock > 900, g$clock - 900, g$clock)
  lapply(seq_len(n), function(i) list(q[i], as.integer(sec[i]), g$off[i] - 1L, g$dn[i], g$dist[i], g$yl[i], match(g$cls[i], PP_CLASSES) - 1L, g$yards[i], g$kind[i],
                                      g$player[i], g$passer[i],   # NA is written as null; NULL would be written as {}
                                      if (g$cls[i] == "pass") as.integer(g$complete[i]) + 2L * as.integer(g$sack[i]) else 0L,
                                      after_a[i], after_h[i]))
}

#' A simulated game's box score in the shape of sim_samples$stats
pb_box <- function(g) {
  add <- function(id, value) { ok <- !is.na(id); if (!any(ok)) return(numeric()); tapply(value[ok], id[ok], sum) }
  pass <- g$cls == "pass" & !g$sack
  parts <- list(passing_yards = add(g$passer[pass], ifelse(g$complete[pass], g$yards[pass], 0)),
                rushing_yards = add(g$player[g$cls == "run"], g$yards[g$cls == "run"]),
                receptions = add(g$player[pass & g$complete], rep(1, sum(pass & g$complete))),
                receiving_yards = add(g$player[pass & g$complete], g$yards[pass & g$complete]),
                anytime_td = add(g$player[g$kind == 1L], rep(1, sum(g$kind == 1L))))
  ids <- unique(unlist(lapply(parts, names)))
  stats::setNames(lapply(ids, function(i) { v <- lapply(parts, function(p) if (i %in% names(p)) p[[i]]); v[!vapply(v, is.null, logical(1))] }), ids)
}

#' Simulate one matchup and summarise it
#' @param target c(margin =, total =) from the game model's own draws
#' @param usage list(away =, home =) from py_usage(), or NULL when a team has no recent plays
pb_matchup <- function(tab, curve, target, usage, n = PB_SIMS, keep = PB_KEEP, boxes = PB_BOXES, ot = "2025") {
  st <- pe_solve(curve, (target[["total"]] - target[["margin"]]) / 2, (target[["total"]] + target[["margin"]]) / 2)
  r <- pe_play(tab, rep(st$away, n), rep(st$home, n), ot = ot)
  a <- rowSums(r$points[, 1:4]); h <- rowSums(r$points[, 5:8])
  w <- pe_weights(a, h, target[["margin"]], target[["total"]])
  if (attr(w, "ess") < 0.2) stop("the game model's margin and total are too far from any simulated game", call. = FALSE)
  s <- r$snaps
  s$sim <- s$game
  s$order <- seq_len(nrow(s))
  if (is.null(usage)) { s$player <- NA_character_; s$passer <- NA_character_ } else s <- py_name(s, n, usage)
  # Draws from the weights: the first `keep` are kept snap by snap, all of them as box scores
  pick <- sample.int(n, max(keep, boxes), replace = TRUE, prob = w)
  whole <- unique(pick)[seq_len(min(keep, length(unique(pick))))]
  by_game <- split(s[s$sim %in% pick, ], s$sim[s$sim %in% pick])
  box <- if (is.null(usage)) NULL else lapply(by_game, pb_box)
  list(summary = list(engine = PB_ENGINE, status = "unvalidated", sims = n, effective_share = pb_num(attr(w, "ess"), 3), periods = pb_periods(r$points, w), drives = pb_drives(s, w), holds = pb_holds(r$points, w),
                      live = pb_live(s, r$points, w), scorers = if (is.null(usage)) NULL else pb_scorers(s, w)),
       games = lapply(seq_along(whole), function(i) list(sim_no = i, away_score = a[whole[i]], home_score = h[whole[i]], plays = pb_plays(by_game[[as.character(whole[i])]], r$points[whole[i], ]))),
       boxes = if (is.null(box)) NULL else lapply(seq_len(boxes), function(i) list(sim_no = i, away_score = a[pick[i]], home_score = h[pick[i]], stats = box[[as.character(pick[i])]])))
}

#' Bundle rows from matchups. Box scores replace the props engine's sample for the same game, because here
#' a team's catches and throws add up; the projections and chances beside them do not change.
#' @param matchups Named list, game_id to pb_matchup()
#' @param names data.frame(player_id, full_name, position) covering every player the plays name
#' @param tables The bundle's tables so far
pb_tables <- function(matchups, names, tables = list()) {
  ids <- names(matchups)
  rows <- function(x) if (length(x)) do.call(rbind, x)
  games <- rows(unlist(lapply(ids, function(g) lapply(matchups[[g]]$games, function(m) {
    data.frame(game_id = g, sim_no = m$sim_no, home_score = as.integer(m$home_score), away_score = as.integer(m$away_score), plays = I(list(m$plays)), stringsAsFactors = FALSE)
  })), recursive = FALSE))
  summaries <- rows(lapply(ids, function(g) data.frame(game_id = g, engine = PB_ENGINE, n_sims = matchups[[g]]$summary$sims, summary = I(list(matchups[[g]]$summary)), stringsAsFactors = FALSE)))
  boxed <- ids[!vapply(matchups, function(m) is.null(m$boxes), logical(1))]
  samples <- rows(unlist(lapply(boxed, function(g) lapply(matchups[[g]]$boxes, function(m) {
    data.frame(game_id = g, sim_no = m$sim_no, home_score = as.integer(m$home_score), away_score = as.integer(m$away_score), stats = I(list(m$stats)), stringsAsFactors = FALSE)
  })), recursive = FALSE))
  used <- unique(unlist(lapply(matchups, function(m) c(unlist(lapply(m$summary$scorers$players, `[[`, "player_id")), unlist(lapply(m$games, function(g) lapply(g$plays, function(p) c(p[[10]], p[[11]]))))))))
  used <- used[!is.na(used)]
  known <- names[match(used, names$player_id), ]
  known$player_id <- used
  known$full_name[is.na(known$full_name)] <- "Unnamed player"
  old <- tables$players
  players <- rbind(old, known[!known$player_id %in% old$player_id, c("player_id", "full_name", "position")])
  keep <- tables$sim_samples
  if (!is.null(keep)) keep <- keep[!keep$game_id %in% boxed, names(samples)]
  out <- list(players = players, sim_games = games, play_summaries = summaries, sim_samples = rbind(keep, samples))
  out[!vapply(out, function(x) is.null(x) || !nrow(x), logical(1))]
}
