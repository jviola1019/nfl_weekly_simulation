# =============================================================================
# FILE: R/play_players.R
# PURPOSE: Give every simulated target and carry to one player, so box scores add up.
#          A player's share comes from his recent targets and carries, pulled toward his
#          team's other players when he has few. Who gets a given throw also depends on how
#          deep it is and whether it is near the goal line. The play itself never changes.
#
# Used with R/play_pool.R and R/play_engine.R. Base R only.
# =============================================================================

PY_AIR <- c(1, 8, 16)           # throws behind the line, short, medium, deep
PY_NEAR <- 10L                  # "near the goal line" is the last 10 yards
PY_DEFAULTS <- list(
  half_life = 6,                # games after which a game counts half
  other_target = 0.064, other_carry = 0.075,   # work that goes to someone without a touch in the last two games (2018-2021, week 5 on)
  prior_target = 8, prior_carry = 6,           # touches' worth of pull toward an even split among recent players
  prior_near = 6, prior_air = 12,              # the same, for the goal-line and depth profiles
  day_target = 28, day_carry = 18)             # how steady shares are from game to game (Dirichlet size)

#' Recent usage of a team before a week
#' @param plays pp_frame() rows of one season
#' @return list(target =, carry =): data.frames id, share, near (goal-line multiplier) and, for targets, four depth weights; the last row is everyone else
py_usage <- function(plays, team, week, opts = PY_DEFAULTS) {
  p <- plays[plays$off == team & plays$week < week, ]
  weeks <- sort(unique(p$week), decreasing = TRUE)
  if (!length(weeks)) return(NULL)
  age <- match(p$week, weeks) - 1L
  w <- 0.5^(age / opts$half_life)
  one <- function(use, id, prior, other, air) {
    recent <- unique(id[use & age < 2L])
    recent <- recent[!is.na(recent)]
    if (!length(recent)) return(NULL)
    k <- match(id, recent)
    keep <- use & !is.na(k)
    f <- factor(k[keep], seq_along(recent))
    n <- as.numeric(tapply(w[keep], f, sum, default = 0))
    share <- (n + prior / length(recent)) / (sum(n) + prior) * (1 - other)
    near <- p$yl[keep] <= PY_NEAR
    team_near <- sum(w[keep][near])
    n_near <- as.numeric(tapply(w[keep] * near, f, sum, default = 0))
    even <- share / sum(share)
    mult <- (n_near + opts$prior_near * even) / (team_near + opts$prior_near) / even
    out <- data.frame(id = c(recent, NA), share = c(share, other), near = c(mult, 1), stringsAsFactors = FALSE)
    if (!is.null(air)) {
      b <- pe_cut(air, PY_AIR)
      league <- as.numeric(table(factor(b[keep], 0:3))) + 1
      league <- league / sum(league)
      for (j in 0:3) {
        nj <- as.numeric(tapply(w[keep] * (b[keep] == j), f, sum, default = 0))
        out[[paste0("air", j)]] <- c((nj + opts$prior_air * league[j + 1]) / (n + opts$prior_air) / league[j + 1], 1)
      }
    }
    out
  }
  air <- ifelse(is.na(p$air), 0, p$air)
  target <- one(p$cls == "pass" & !p$sack & !is.na(p$target), p$target, opts$prior_target, opts$other_target, air)
  carry <- one(p$cls == "run" & !p$scramble & !is.na(p$rusher), p$rusher, opts$prior_carry, opts$other_carry, NULL)
  last <- p[p$week == weeks[1] & !is.na(p$passer) & p$cls == "pass", "passer"]
  passer <- if (length(last)) names(sort(table(last), decreasing = TRUE))[1] else NA_character_
  if (is.null(target) || is.null(carry)) return(NULL)
  list(target = target, carry = carry, passer = passer)
}

# One row of player weights per simulated game
py_day <- function(n, share, size) {
  g <- matrix(stats::rgamma(n * length(share), shape = rep(pmax(share * size, 1e-3), each = n)), n)
  g / pmax(rowSums(g), 1e-300)
}

#' Hand out one team's targets or carries
#' @param sim Simulated game of each touch, numbered 1..n
#' @param use A table from py_usage()
#' @return row of `use` for each touch
py_assign <- function(sim, near, air, use, n, size) {
  day <- py_day(n, use$share, size)
  bucket <- if (is.null(use$air0)) rep(0L, length(sim)) else pe_cut(ifelse(is.na(air), 0, air), PY_AIR)
  out <- integer(length(sim))
  for (g in 0:1) for (b in unique(bucket)) {
    i <- which(near == (g == 1L) & bucket == b)
    if (!length(i)) next
    m <- (if (g == 1L) use$near else rep(1, nrow(use))) * (if (is.null(use$air0)) 1 else use[[paste0("air", b)]])
    w <- day * rep(m, each = n)
    cum <- w
    if (ncol(w) > 1L) for (j in 2:ncol(w)) cum[, j] <- cum[, j - 1L] + w[, j]
    u <- stats::runif(length(i)) * cum[sim[i], ncol(cum)]
    out[i] <- 1L + as.integer(rowSums(cum[sim[i], , drop = FALSE] < u))
  }
  pmin(out, nrow(use))
}

#' Name the player on every snap of one simulated matchup
#' @param snaps Snaps of one matchup from pe_run(); `sim` numbers its games 1..n
#' @param usage list(away =, home =) from py_usage()
#' @return snaps with `player` (receiver, runner or passer; NA for everyone else) and `passer`
py_name <- function(snaps, n, usage, opts = PY_DEFAULTS) {
  snaps$player <- NA_character_
  snaps$passer <- NA_character_
  for (side in 1:2) {
    u <- usage[[side]]
    mine <- snaps$off == side
    snaps$passer[mine & snaps$cls == "pass"] <- u$passer
    snaps$player[mine & snaps$cls == "run" & snaps$scramble] <- u$passer
    t <- which(mine & snaps$cls == "pass" & !snaps$sack & snaps$aimed)
    snaps$player[t] <- u$target$id[py_assign(snaps$sim[t], snaps$yl[t] <= PY_NEAR, snaps$air[t], u$target, n, opts$day_target)]
    r <- which(mine & snaps$cls == "run" & !snaps$scramble)
    snaps$player[r] <- u$carry$id[py_assign(snaps$sim[r], snaps$yl[r] <= PY_NEAR, NULL, u$carry, n, opts$day_carry)]
  }
  snaps
}
