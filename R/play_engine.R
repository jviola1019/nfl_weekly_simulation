# =============================================================================
# FILE: R/play_engine.R
# PURPOSE: Simulate games one snap at a time by drawing whole real snaps from the pool
#          (R/play_pool.R) that match the state of the game: down, distance, field
#          position, lead, clock and timeouts. Many games step together, so base R is
#          fast enough and no compiler or package is needed.
#
# One number per team sets its strength: how much more often its good runs and passes are
# drawn than its bad ones, by a response learned from real games (pe_response). It never
# changes a play, the run-pass choice, or a fourth-down decision. The existing game model still sets the win chance, spread and total; games are
# weighted to it (pe_weights), never edited.
#
# Realism test: reports/2026-12-25/play-realism-v1/PROTOCOL.md
# =============================================================================

PE_MIN_CELL <- 25       # a cell with fewer real snaps hands over to the next, coarser level
PE_LEVELS <- 8L
PE_EPA_CAP <- 4         # one freak play must not own a cell
PE_RESPONSE_EPA <- c(-1.2, -0.4, 0.1, 0.4, 1.5)   # where the response bins of a run or pass begin
PE_CLOCK_RUNS <- 15     # seconds between snaps above which the clock kept running
PE_HALF_SLACK <- 3      # a snap that ended a half in the pool ends it here with at most this much more on the clock
PE_MAX_STEPS <- 420L    # snaps and kickoffs in one game; the longest real game is well under this
PE_SNAP_SECONDS <- 7     # how long the ball is in play on one snap
PE_CLOSE <- 3L          # a drawn snap this near the needed spot keeps its real first down or touchdown

pe_cut <- function(x, breaks) findInterval(x, breaks)   # 0 below the first break

PE_YL <- c(1, 2, 3, 4, 6, 8, 11, 14, 17, 21, 26, 31, 34, 37, 41, 46, 51, 56, 61, 66, 71, 76, 81, 86, 91, 96)
PE_YL_WIDE <- c(1, 3, 6, 11, 21, 31, 41, 51, 61, 71, 81, 91)
PE_YL_ZONE <- c(1, 6, 11, 21, 41, 91)
PE_YL_HURRY <- c(1, 4, 8, 13, 21, 31, 39, 46, 56, 71)   # late: end zone, sure kick, long kick, out of range
PE_DIST <- c(1:10, 11, 13, 16, 21)
PE_DIST_WIDE <- c(1, 2, 3, 4, 6, 8, 11, 16)
PE_DIST_4TH <- c(1, 2, 3, 5, 7, 11)
PE_LEAD <- c(-16, -11, -8, -3, 0, 1, 4, 9, 17)   # down 9 to 11 a field goal leaves one score; down 12 to 16 it does not

#' The cell of a state at every level, finest first; one column per level.
#' The last two minutes of a half read the clock closely; the rest of the game reads the field closely.
pe_keys <- function(half, clock, dn, dist, yl, lead, to_off, to_def) {
  fourth <- dn == 4L
  l9 <- pe_cut(lead, PE_LEAD)
  l6 <- pe_cut(lead, c(-11, -8, 0, 1, 9, 17))
  l3 <- pe_cut(lead, c(0, 1))
  l7 <- pe_cut(lead, c(-16, -11, -8, -3, 0, 1, 9))
  yf <- pe_cut(yl, PE_YL)
  yw <- pe_cut(yl, PE_YL_WIDE)
  yz <- pe_cut(yl, PE_YL_ZONE)
  yh <- pe_cut(yl, PE_YL_HURRY)
  df <- ifelse(fourth, pe_cut(dist, PE_DIST_4TH), pe_cut(dist, PE_DIST))
  dw <- ifelse(fourth, df, pe_cut(dist, PE_DIST_WIDE))
  d3 <- pe_cut(dist, c(4, 11))
  d4 <- pe_cut(dist, c(2, 4, 7))
  goal <- as.integer(dist >= yl)
  key <- function(...) {
    v <- list(...)
    k <- 0
    for (i in seq(1, length(v), 2)) k <- k * v[[i + 1L]] + v[[i]]
    k * 2
  }
  # 0 first quarter, 1 second, 2 third, 3 fourth until 5:00, 4 the last five minutes (overtime reads as the fourth)
  part <- ifelse(half == 1L, as.integer(clock <= 900), ifelse(half == 2L & clock > 900, 2L, ifelse(clock > 300, 3L, 4L)))
  p3 <- ifelse(part <= 2L, 1L, part)
  # On fourth down what matters most is whether the team must score, and how soon
  need <- ifelse(p3 == 1L, 0L, ifelse(lead < -11, 6L, ifelse(lead < -8, 1L, ifelse(lead < -3, 2L, ifelse(lead < 0, 3L, ifelse(lead == 0, 4L, 5L))))))
  # and whether a field goal helps: 1 yes (tied, down 1 to 3, down 9 to 11), 2 no (it takes a touchdown), 3 ahead
  helps <- c(0L, 1L, 2L, 1L, 1L, 3L, 2L)[need + 1L]
  # In the last five minutes every play answers to the exact kind of lead, so that is the last thing to give up
  end <- p3 == 4L
  l6 <- ifelse(end, l7, l6)
  l3 <- ifelse(end, l7, l3)
  spot <- pe_cut(yl, c(13, 39, 56))
  pick <- function(a, b) ifelse(fourth, a, b)
  usual <- cbind(
    key(dn, 5, df, 16, yf, 27, l9, 12, part, 5),
    key(dn, 5, df, 16, pick(yf, yw), 27, pick(l9, l6), 12, pick(p3, part), 5),
    key(dn, 5, dw, 16, yw, 27, pick(l9, l6), 12, p3, 5),
    key(dn, 5, pick(d3, dw), 16, pick(yh, yz), 27, pick(l7, l3), 12, p3, 5),
    key(dn, 5, pick(d3, dw), 16, pick(yh, yz), 27, pick(need, goal), 12, pick(p3, 0L), 5),
    key(dn, 5, pick(d4, 0L), 16, pick(yh, yz), 27, pick(need, 0L), 12, pick(p3, 0L), 5),
    key(dn, 5, pick(d4, 0L), 16, pick(yh, yz), 27, pick(helps, 0L), 12, pick(p3, 0L), 5),
    key(dn, 5, 0, 16, pick(spot, 0L), 27, pick(helps, 0L), 12, 0, 5))
  # The last two minutes of a half
  second <- as.integer(half > 1L)
  c7 <- pe_cut(clock, c(0, 6, 11, 17, 26, 41, 76))
  c4 <- pe_cut(clock, c(0, 6, 17, 41))
  in2 <- function(a, b) ifelse(second == 1L, a, b)         # the lead hardly matters just before halftime
  lm <- in2(pe_cut(lead, c(-11, -8, -3, 0, 1, 9)), 0L)
  hl <- in2(ifelse(lead > 0, 3L, ifelse(lead >= -3 | lead >= -11 & lead < -8, 1L, 2L)), 0L)
  to <- as.integer(to_off > 0) * 3L + in2(pmin(2L, pmax(0L, to_def)), 0L)
  # With seconds left the down and distance no longer matter; the spot and the clock do
  brief <- clock <= 16 & !fourth
  dh <- ifelse(brief, 1L, dn)
  d3h <- ifelse(brief, 0L, d3)
  dl <- pick(d4, 0L)
  hurry <- cbind(
    key(second, 2, dn, 5, dw, 16, yh, 12, in2(l9, 0L), 12, c7, 9, to, 6),
    key(second, 2, dh, 5, d3h, 16, yh, 12, lm, 12, in2(c4, c7), 9, in2(to, 0L), 6),
    key(second, 2, dh, 5, d3h, 16, yh, 12, lm, 12, c4, 9, in2(0L, to), 6),
    key(second, 2, dh, 5, in2(0L, d3h), 16, yh, 12, lm, 12, c4, 9, 0, 6),
    key(second, 2, as.integer(fourth), 5, dl, 16, yh, 12, lm, 12, c4, 9, 0, 6),
    key(second, 2, as.integer(fourth), 5, dl, 16, spot, 12, lm, 12, as.integer(clock > 40), 9, 0, 6),
    key(second, 2, as.integer(fourth), 5, dl, 16, spot, 12, hl, 12, 0, 9, 1, 6),
    key(second, 2, as.integer(fourth), 5, 0, 16, spot, 12, hl, 12, 0, 9, 0, 6)) + 1
  late <- clock <= 120 & half < 3L | half == 3L & clock <= 120
  usual[late, ] <- hurry[late, ]
  usual
}

#' How a snap's outcome answers to team strength, learned from the pool
#'
#' Each run and pass falls in a bin: a turnover, a sack, or its expected points added. The response of a bin is the
#' log-rate slope of that outcome on the points the market expected from the team with the ball, within down and
#' field zone. Good teams make more good plays, but the slope levels off: a turnover costs far more than a short loss
#' and is only a little rarer for a good team. Weighting by expected points added alone moved turnovers too much, and
#' the first version failed its test on 2023 with 1.2 points too many of them.
#' @return one number per snap, scaled to the spread of the capped expected points added
pe_response <- function(plays, lines) {
  capped <- pmax(-PE_EPA_CAP, pmin(PE_EPA_CAP, plays$epa))
  if (is.null(lines)) return(capped)
  g <- lines[match(plays$game_id, lines$game_id), ]
  if (anyNA(g$spread_line) || anyNA(g$total_line)) stop("pe_response: a game has no closing line", call. = FALSE)
  points <- (g$total_line + ifelse(plays$off == plays$home, 1, -1) * g$spread_line) / 2
  use <- plays$usable & plays$cls %in% c("run", "pass")
  cell <- paste(plays$cls, plays$dn, pe_cut(plays$yl, c(11, 21, 41, 61, 81)))[use]
  x <- points[use] - stats::ave(points[use], cell)
  bin <- paste(plays$cls, pe_cut(capped, PE_RESPONSE_EPA))
  bin[plays$sack] <- "sack"
  bin[plays$kind %in% PP_KINDS[c("turnover", "defense_td")]] <- "turnover"
  slope <- tapply(x, bin[use], mean) / mean(x^2)
  out <- unname(slope[bin])
  out[is.na(out) | !use] <- 0
  # Pace: teams the market expects to score more also snap sooner, so part of a strong offense is extra plays
  on <- use & plays$kind == 0L & plays$el >= PE_CLOCK_RUNS & plays$clock > 120 & plays$half < 3L
  cell <- paste(plays$cls, plays$half, plays$clock > 900, pe_cut(plays$lead, PE_LEAD))[on]
  x <- points[on] - stats::ave(points[on], cell)
  slow <- plays$el[on] - stats::ave(plays$el[on], cell)
  out[on] <- out[on] + sum(x * slow) / sum(x^2) * pmax(-2, pmin(2, slow / stats::sd(slow))) / stats::sd(slow)
  out * stats::sd(capped[use]) / stats::sd(out[use])
}

#' Build the tables the engine draws from
#' @param plays,kicks,tries From pp_frame(), pp_kicks(), pp_tries()
#' @param half_life Seasons after which a season counts half (Inf: all alike)
#' @param fourth_half_life The same for fourth downs, where coaches have changed fastest
#' @param lines data.frame(game_id, spread_line, total_line) of the pool's games, for pe_response(); NULL weights by expected points added
#' @param strength The strength of the team with the ball in each real snap's own game (pe_real_strengths()).
#'   Teams that lead are usually better teams, so without this a simulated leader would be strengthened twice.
pe_tables <- function(plays, kicks, tries, half_life = 1, fourth_half_life = half_life / 2, strength = 0, lines = NULL) {
  plays$strength <- strength
  plays$response <- pe_response(plays, lines)
  plays$aimed <- !is.na(plays$target)          # a throw at someone, not one thrown away
  p <- plays[plays$usable, ]
  age <- max(p$season) - p$season
  base <- 0.5^(age / ifelse(p$dn == 4L, fourth_half_life, half_life))
  keys <- pe_keys(p$half, p$clock, p$dn, p$dist, p$yl, p$lead, p$to_off, p$to_def)
  cls <- match(p$cls, c("run", "pass"), nomatch = 3L)
  levels <- lapply(seq_len(PE_LEVELS), function(l) {
    k <- keys[, l]
    o <- order(k)
    ks <- k[o]
    first <- which(c(TRUE, ks[-1] != ks[-length(ks)]))
    count <- diff(c(first, length(ks) + 1L))
    b <- base[o]
    cell <- rep(seq_along(first), count)
    enough <- rowsum(b, cell)[, 1]^2 / rowsum(b^2, cell)[, 1] >= PE_MIN_CELL   # effective number of real snaps
    list(order = o, key = ks[first], start = first, n = count, enough = enough, group = match(ks * 4 + cls[o], unique(ks * 4 + cls[o])))
  })
  kk <- kicks[kicks$ok, ]
  late <- kk$half == 2L & kk$clock <= 300 & kk$lead < 0
  tr <- tries
  leads <- -30:30
  two_late <- vapply(leads, function(x) {
    near <- tr$late & tr$lead == x
    (sum(tr$two[near]) + 5 * mean(tr$two[tr$late])) / (sum(near) + 5)
  }, numeric(1))
  # How often a gain reaches g yards, from snaps with room to run; a power law past 50
  open <- p$cls %in% c("run", "pass") & p$yl >= 60
  reach <- vapply(1:99, function(g) mean(p$yards[open] >= g), numeric(1))
  slope <- log(reach[50] / reach[25]) / log(50 / 25)
  reach[51:99] <- reach[50] * ((51:99) / 50)^slope
  list(p = p[c("half", "clock", "dn", "dist", "yl", "yards", "el", "kind", "adv", "first", "again", "next_yl", "touchback", "used_off", "used_def",
               "sack", "complete", "scramble", "int", "air", "aimed")],
       cls = match(p$cls, PP_CLASSES), response = p$response, tilted = cls < 3L, base = base, strength = p$strength, levels = levels,
       kicks = kk, kick_late = which(late), kick_usual = which(!late),
       two_early = mean(tr$two[!tr$late]), two_late = two_late, carry = reach, two_good = mean(tr$good[tr$two]), xp_good = mean(tr$good[!tr$two]),
       punt_net = as.integer(stats::median((p$yl + p$next_yl - 100L)[p$cls == "punt" & p$kind == 4L & !p$touchback], na.rm = TRUE)),
       after_safety = c(55L, 60L, 62L, 64L, 65L, 66L, 68L, 70L, 72L, 75L, 80L))
}

#' Drawing weights for a set of strengths, laid end to end so one search serves every game
pe_weights_for <- function(tab, strengths) {
  out <- vector("list", PE_LEVELS)
  for (l in seq_len(PE_LEVELS)) {
    lv <- tab$levels[[l]]
    e <- tab$response[lv$order]
    b <- tab$base[lv$order]
    tilted <- tab$tilted[lv$order]
    own <- tab$strength[lv$order]
    base_sum <- rowsum(b, lv$group, reorder = FALSE)[, 1]
    cum <- lapply(strengths, function(s) {
      w <- ifelse(tilted, b * exp((s - own) * e), b)
      # each kind of play keeps its real share of the cell
      cumsum(w * (base_sum / rowsum(w, lv$group, reorder = FALSE)[, 1])[lv$group])
    })
    size <- max(vapply(cum, function(x) x[length(x)], numeric(1))) + 1
    out[[l]] <- list(cum = unlist(Map(function(x, i) x + (i - 1) * size, cum, seq_along(cum)), use.names = FALSE), size = size, n = length(e))
  }
  out
}

# Draw one pool row for each state. `s` is the column of strengths for the team with the ball
pe_draw <- function(tab, wts, keys, s) {
  m <- nrow(keys)
  row <- integer(m)
  level <- integer(m)
  open <- seq_len(m)
  for (l in seq_len(PE_LEVELS)) {
    lv <- tab$levels[[l]]
    c0 <- match(keys[open, l], lv$key)
    ok <- !is.na(c0) & (lv$enough[c0] | l == PE_LEVELS)
    ok[is.na(ok)] <- FALSE
    if (any(ok)) {
      i <- open[ok]
      cell <- c0[ok]
      w <- wts[[l]]
      off <- (s[i] - 1L) * w$n
      a <- off + lv$start[cell] - 1L
      b <- a + lv$n[cell]
      lo <- ifelse(lv$start[cell] == 1L, (s[i] - 1) * w$size, w$cum[pmax(a, 1L)])
      u <- lo + stats::runif(length(i)) * (w$cum[b] - lo)
      hit <- pmin(pmax(findInterval(u, w$cum, checkSorted = FALSE, checkNA = FALSE) + 1L, a + 1L), b)
      row[i] <- lv$order[hit - off]
      level[i] <- l
      open <- open[!ok]
    }
    if (!length(open)) break
  }
  if (length(open)) stop("pe_draw: no real snap for ", length(open), " states", call. = FALSE)
  list(row = row, level = level)
}

#' Simulate games
#' @param tab Tables from pe_tables()
#' @param strengths Numeric vector of the distinct strengths in use
#' @param away,home Index into `strengths` per game (length n)
#' @param start Optional data.frame of n mid-game states: half, clock, off (1 away, 2 home), dn, dist, yl, away, home, to_away, to_home, second (who receives the second half)
#' @param ot "2012": a first-possession touchdown ends overtime. "2025": both teams get the ball
#' @param log Keep every snap?
#' @return list(points = n x 8 (away q1-q4, home q1-q4), snaps = data.frame or NULL, ledger = scoring plays counted as they happen, steps)
pe_run <- function(tab, strengths, away, home, start = NULL, ot = c("2012", "2025"), log = TRUE, wts = pe_weights_for(tab, strengths)) {
  ot <- match.arg(ot)
  n <- length(away)
  stopifnot(length(home) == n)
  P <- tab$p
  team_s <- cbind(as.integer(away), as.integer(home))
  score <- matrix(0L, n, 2)
  tos <- matrix(3L, n, 2)
  points <- matrix(0L, n, 8)
  ledger <- matrix(0L, n, 6, dimnames = list(NULL, c("touchdown", "defense_td", "return_td", "field_goal", "safety", "try_points")))
  book <- function(i, what, k = 1L) if (length(i)) ledger[i, what] <<- ledger[i, what] + as.integer(k)
  if (is.null(start)) {
    half <- rep(1L, n); clock <- rep(1800, n); second <- sample(1:2, n, replace = TRUE)   # who receives the second-half kickoff
    kicker <- second; off <- 3L - second; dn <- dist <- yl <- rep(0L, n); poss <- rep(0L, n)
  } else {
    half <- as.integer(start$half); clock <- as.numeric(start$clock); second <- as.integer(start$second); kicker <- rep(0L, n); off <- as.integer(start$off)
    dn <- as.integer(start$dn); dist <- as.integer(start$dist); yl <- as.integer(start$yl); score[] <- as.integer(c(start$away, start$home))
    tos[] <- as.integer(c(start$to_away, start$to_home)); poss <- rep(2L, n)
  }
  live <- rep(TRUE, n)
  out <- vector("list", PE_MAX_STEPS)
  steps <- 0L
  add <- function(i, team, pts) {
    if (!length(i)) return(invisible())
    ix <- cbind(i, team)
    score[ix] <<- score[ix] + as.integer(pts)
    q <- pmin(4L, ifelse(half[i] == 1L, 1L + (clock[i] <= 900), ifelse(half[i] == 2L, 3L + (clock[i] <= 900), 4L)))
    px <- cbind(i, (team - 1L) * 4L + q)
    points[px] <<- points[px] + as.integer(pts)
  }
  try_after <- function(i, team) {   # the kick or the two-point try
    if (!length(i)) return(invisible())
    lead <- score[cbind(i, team)] - score[cbind(i, 3L - team)]
    late <- half[i] == 2L & clock[i] <= 900 | half[i] == 3L
    p2 <- ifelse(late, tab$two_late[pmin(30L, pmax(-30L, lead)) + 31L], tab$two_early)
    two <- stats::runif(length(i)) < p2
    good <- stats::runif(length(i)) < ifelse(two, tab$two_good, tab$xp_good)
    add(i, team, good * ifelse(two, 2L, 1L))
    book(i, "try_points", good * ifelse(two, 2L, 1L))
  }
  while (any(live)) {
    steps <- steps + 1L
    if (steps > PE_MAX_STEPS) stop("pe_run: a game did not finish", call. = FALSE)
    # A finished half: second half, overtime, or done
    z <- which(live & clock <= 0)
    if (length(z)) {
      h1 <- z[half[z] == 1L]
      half[h1] <- 2L; clock[h1] <- 1800; kicker[h1] <- 3L - second[h1]; tos[h1, ] <- 3L
      h2 <- setdiff(z, h1)
      tied <- h2[half[h2] == 2L & score[h2, 1] == score[h2, 2]]
      live[setdiff(h2, tied)] <- FALSE
      half[tied] <- 3L; clock[tied] <- 600; tos[tied, ] <- 2L; poss[tied] <- 0L
      kicker[tied] <- sample(1:2, length(tied), replace = TRUE)
    }
    # Kickoffs
    k <- which(live & kicker > 0L)
    if (length(k)) {
      kt <- kicker[k]
      lead <- score[cbind(k, kt)] - score[cbind(k, 3L - kt)]
      late <- half[k] == 2L & clock[k] <= 300 & lead < 0 & length(tab$kick_late) >= PE_MIN_CELL
      r <- integer(length(k))
      r[late] <- tab$kick_late[sample.int(length(tab$kick_late), sum(late), replace = TRUE)]
      r[!late] <- tab$kick_usual[sample.int(length(tab$kick_usual), sum(!late), replace = TRUE)]
      kk <- tab$kicks[r, ]
      clock[k] <- clock[k] - kk$el
      ret <- kk$td & half[k] != 3L
      add(k[ret], 3L - kt[ret], 6L)
      book(k[ret], "return_td")
      try_after(k[ret], 3L - kt[ret])
      kicker[k[ret]] <- 3L - kt[ret]
      go <- !ret
      i <- k[go]
      off[i] <- ifelse(kk$kept[go], kt[go], 3L - kt[go])
      st <- kk$start[go]
      st[is.na(st)] <- 75
      yl[i] <- as.integer(st); dn[i] <- 1L; dist[i] <- pmin(10L, yl[i]); kicker[i] <- 0L
      poss[i] <- poss[i] + 1L
    }
    a <- which(live & kicker == 0L & clock > 0)
    if (!length(a)) next
    o <- off[a]
    d <- 3L - o
    lead <- score[cbind(a, o)] - score[cbind(a, d)]
    key <- pe_keys(half[a], clock[a], dn[a], dist[a], yl[a], lead, tos[cbind(a, o)], tos[cbind(a, d)])
    got <- pe_draw(tab, wts, key, team_s[cbind(a, o)])
    r <- got$row
    cls <- tab$cls[r]
    kind <- P$kind[r]; adv <- P$adv[r]; first <- P$first[r]; again <- P$again[r]; el <- P$el[r]
    y0 <- yl[a]; d0 <- dist[a]
    near_y <- abs(y0 - P$yl[r]) <= PE_CLOSE
    near_d <- abs(d0 - P$dist[r]) <= PE_CLOSE
    scrimmage <- cls <= 2L
    # A half that ended on this snap in the pool ends here only when the clock is as short
    over <- kind == 9L & clock[a] > P$clock[r] + PE_HALF_SLACK
    kind[over] <- ifelse(cls[over] == match("punt", PP_CLASSES), 4L, 0L)      # a punt is still a punt
    adv[over] <- P$yards[r][over]
    first[over] <- adv[over] >= d0[over]
    gained <- P$adv[r] >= P$dist[r]
    auto <- first & !gained & !over
    td <- kind == 1L
    adv[td] <- P$yl[r][td]
    # Touchdowns: the real result when the spot is close, the yards when it is not
    on <- scrimmage & kind %in% c(0L, 1L, 6L)
    adv[on & kind == 6L] <- P$yards[r][on & kind == 6L]
    # A real touchdown from closer in would have kept going: carry it on as often as long gains do
    far <- which(on & td & !near_y & y0 > P$yl[r])
    if (length(far)) {
      from <- P$yl[r][far]
      goes <- stats::runif(length(far)) < tab$carry[y0[far]] / tab$carry[from]
      adv[far] <- ifelse(goes, y0[far], from + floor(stats::runif(length(far)) * (y0[far] - from)))
    }
    score_td <- ifelse(near_y, td, adv >= y0) & on
    adv[score_td] <- y0[score_td]
    short <- on & !score_td & adv >= y0
    adv[short] <- y0[short] - 1L
    # First downs: likewise
    f <- on & !score_td
    fd <- ifelse(near_d, first, auto | adv >= d0)
    fd[!f] <- first[!f]
    # A penalty's yards are walked off from here: enough for a first down, or the down is played again
    flag <- cls == match("penalty", PP_CLASSES) & kind == 0L & !near_d
    fd[flag] <- (auto | adv >= d0)[flag]
    again[flag] <- !fd[flag]
    push <- f & fd & !auto & adv < d0
    adv[push] <- pmin(d0[push], y0[push] - 1L)
    hold <- f & !fd & !again & adv >= d0
    adv[hold] <- pmax(0L, d0[hold] - 1L)
    kind[on] <- ifelse(score_td[on], 1L, ifelse(fd[on] | again[on] | dn[a][on] < 4L, 0L, 6L))
    # Anything else that would run out of downs hands the ball over
    kind[kind == 0L & !fd & !again & dn[a] == 4L] <- 6L
    adv[!on & kind == 0L & adv >= y0] <- y0[!on & kind == 0L & adv >= y0] - 1L
    adv <- pmax(adv, y0 - 99L)
    yards <- ifelse(cls == 2L & !P$complete[r] & !P$sack[r] & !P$scramble[r], 0L, ifelse(on, P$yards[r] + (adv - ifelse(td, P$yl[r], ifelse(P$kind[r] == 0L & !over, P$adv[r], P$yards[r]))), P$yards[r]))
    yards[!scrimmage] <- 0L
    yards <- pmin(yards, y0)
    left <- clock[a] - el
    # A real snap that left time on its own clock leaves the same share here: teams with less time hurry
    short <- left <= 0 & kind == 0L & P$clock[r] > P$el[r]
    left[short] <- pmax(as.numeric(clock[a][short] > PE_SNAP_SECONDS), floor(clock[a][short] * (1 - P$el[r][short] / P$clock[r][short])))
    # The two-minute warning stops the clock at 2:00, or when the snap that crosses it is over
    warn <- half[a] < 3L & clock[a] > 120 & left < 120 & kind == 0L
    left[warn] <- pmin(120, clock[a][warn] - pmin(el[warn], PE_SNAP_SECONDS))
    el <- clock[a] - left
    done_half <- kind == 9L | left <= 0
    if (log) out[[steps]] <- list(game = a, half = half[a], clock = clock[a], off = o, dn = dn[a], dist = d0, yl = y0, lead = lead, away = score[a, 1], home = score[a, 2],
                                  cls = cls, yards = as.integer(yards), kind = ifelse(kind == 0L & done_half, 9L, kind), first = fd & kind == 0L & !done_half, again = again, adv = as.integer(adv),
                                  el = pmin(el, clock[a]), to_off = tos[cbind(a, o)], to_def = tos[cbind(a, d)], row = r, level = got$level)
    # Timeouts
    tos[cbind(a, o)] <- pmax(0L, tos[cbind(a, o)] - P$used_off[r])
    tos[cbind(a, d)] <- pmax(0L, tos[cbind(a, d)] - P$used_def[r])
    # Points
    p1 <- kind == 1L; p2 <- kind == 2L; p7 <- kind == 7L; p8 <- kind == 8L
    add(a[p1], o[p1], 6L); add(a[p7], d[p7], 6L); add(a[p2], o[p2], 3L); add(a[p8], d[p8], 2L)
    book(a[p1], "touchdown"); book(a[p7], "defense_td"); book(a[p2], "field_goal"); book(a[p8], "safety")
    in_ot <- half[a] == 3L
    now <- score[cbind(a, o)] - score[cbind(a, d)]
    ends <- kind != 0L
    stop_ot <- in_ot & ends & now != 0L & (if (ot == "2012") (p1 | p7 | p8 | poss[a] >= 2L) else (p7 | p8 | poss[a] >= 2L))
    t1 <- p1 & !stop_ot
    t7 <- p7 & !stop_ot
    try_after(a[t1], o[t1])
    try_after(a[t7], d[t7])
    clock[a] <- ifelse(done_half, 0, left)
    live[a[stop_ot]] <- FALSE
    # Who has the ball next
    kicker[a[p1 | p2]] <- o[p1 | p2]
    kicker[a[p7]] <- d[p7]
    sf <- which(p8)
    if (length(sf)) {
      i <- a[sf]
      off[i] <- d[sf]; yl[i] <- sample(tab$after_safety, length(i), replace = TRUE); dn[i] <- 1L; dist[i] <- 10L; poss[i] <- poss[i] + 1L
    }
    sw <- which(kind %in% 3:6)
    if (length(sw)) {
      i <- a[sw]
      moved <- P$next_yl[r][sw] + (P$yl[r][sw] - y0[sw])
      plain <- 100L - (y0[sw] - ifelse(kind[sw] == 6L, adv[sw], 0L))
      new <- ifelse(kind[sw] == 6L | is.na(moved), plain, moved)
      new[kind[sw] == 4L & P$touchback[r][sw]] <- 80L
      no_end <- kind[sw] == 4L & is.na(moved)                 # it ended the real half, so nobody took over
      new[no_end] <- ifelse(y0[sw][no_end] <= tab$punt_net, 80L, 100L - y0[sw][no_end] + tab$punt_net)
      off[i] <- d[sw]; yl[i] <- as.integer(pmin(99L, pmax(1L, new))); dn[i] <- 1L; dist[i] <- pmin(10L, yl[i]); poss[i] <- poss[i] + 1L
    }
    st <- which(kind == 0L)
    if (length(st)) {
      i <- a[st]
      ny <- as.integer(pmin(99L, pmax(1L, y0[st] - adv[st])))
      fresh <- fd[st]
      yl[i] <- ny
      dist[i] <- as.integer(ifelse(fresh, pmin(10L, ny), pmin(ny, pmax(1L, d0[st] - adv[st]))))
      dn[i] <- ifelse(fresh, 1L, ifelse(again[st], dn[i], dn[i] + 1L))
    }
  }
  snaps <- NULL
  if (log) {
    out <- out[!vapply(out, is.null, logical(1))]
    snaps <- as.data.frame(stats::setNames(lapply(names(out[[1]]), function(v) unlist(lapply(out, `[[`, v), use.names = FALSE)), names(out[[1]])))
    snaps <- snaps[order(snaps$game), ]
    snaps$cls <- PP_CLASSES[snaps$cls]
    for (v in c("sack", "complete", "scramble", "int", "air", "aimed")) snaps[[v]] <- P[[v]][snaps$row]
  }
  colnames(points) <- c(paste0("away_q", 1:4), paste0("home_q", 1:4))
  list(points = points, snaps = snaps, ledger = ledger, steps = steps)
}

#' Average points as a smooth function of the two strengths, from a grid of simulated games
#' @return function(away_strength, home_strength) -> matrix(away points, home points), with the grid kept as attributes
pe_points_curve <- function(tab, grid = seq(-0.6, 0.6, length.out = 9), n = 1500L, form = 0, ot = "2012") {
  g <- expand.grid(a = seq_along(grid), h = seq_along(grid))
  r <- pe_play(tab, grid[rep(g$a, each = n)], grid[rep(g$h, each = n)], form = form, ot = ot, log = FALSE)
  id <- rep(seq_len(nrow(g)), each = n)
  y <- cbind(rowsum(rowSums(r$points[, 1:4]), id)[, 1], rowsum(rowSums(r$points[, 5:8]), id)[, 1]) / n
  x <- data.frame(own = c(grid[g$a], grid[g$h]), opp = c(grid[g$h], grid[g$a]), y = c(y[, 1], y[, 2]))   # both teams follow one curve
  fit <- stats::lm(y ~ own + I(own^2) + I(own^3) + opp + I(opp^2) + own:opp, x)
  b <- stats::coef(fit)
  one <- function(o, p) b[[1]] + b[[2]] * o + b[[3]] * o^2 + b[[4]] * o^3 + b[[5]] * p + b[[6]] * p^2 + b[[7]] * o * p
  structure(function(away, home) cbind(away = one(away, home), home = one(home, away)), range = range(grid), rmse = stats::sigma(fit))
}

#' The two strengths whose average points match the targets
pe_solve <- function(curve, away_points, home_points) {
  lim <- attr(curve, "range")
  a <- h <- rep(0, length(away_points))
  e <- 1e-4
  for (i in 1:40) {
    f <- curve(a, h)
    ra <- f[, 1] - away_points
    rh <- f[, 2] - home_points
    if (max(abs(c(ra, rh))) < 1e-6) break
    fa <- (curve(a + e, h) - f) / e
    fh <- (curve(a, h + e) - f) / e
    det <- fa[, 1] * fh[, 2] - fh[, 1] * fa[, 2]
    a <- pmin(lim[2], pmax(lim[1], a - (fh[, 2] * ra - fh[, 1] * rh) / det))
    h <- pmin(lim[2], pmax(lim[1], h - (fa[, 1] * rh - fa[, 2] * ra) / det))
  }
  data.frame(away = a, home = h, miss = pmax(abs(ra), abs(rh)))
}

#' The strength each real team had in its own game, read from that game's closing line
#' @param plays pp_frame() rows; @param lines data.frame(game_id, spread_line, total_line), spread positive when the home team is favoured
pe_real_strengths <- function(plays, lines, curve) {
  g <- lines[match(plays$game_id, lines$game_id), ]
  if (anyNA(g$spread_line) || anyNA(g$total_line)) stop("pe_real_strengths: a game has no closing line", call. = FALSE)
  u <- unique(data.frame(s = g$spread_line, t = g$total_line))
  x <- pe_solve(curve, (u$t - u$s) / 2, (u$t + u$s) / 2)
  i <- match(paste(g$spread_line, g$total_line), paste(u$s, u$t))
  ifelse(plays$off == plays$home, x$home[i], x$away[i])
}

#' Simulate with a strength per game and team. `form` is the spread of a team's day-to-day form.
#' Strengths are snapped at random to a fine ladder, so any number of matchups shares one set of weights.
pe_play <- function(tab, away, home, form = 0, step = 0.05, ...) {
  n <- length(away)
  x <- c(away, home) + if (form > 0) stats::rnorm(2 * n, 0, form) else 0
  k <- floor(x / step + stats::runif(2 * n))
  ladder <- sort(unique(k))
  id <- match(k, ladder)
  pe_run(tab, ladder * step, id[seq_len(n)], id[n + seq_len(n)], ...)
}

#' Weights that move the average margin and total of simulated games onto a target, changing them as little as possible
#' @return weights that sum to 1, with the effective share of games and the largest weight as attributes
pe_weights <- function(away, home, margin, total) {
  x <- cbind(home - away - margin, home + away - total)
  sc <- pmax(1e-9, apply(x, 2, stats::sd))
  z <- sweep(x, 2, sc, "/")
  b <- c(0, 0)
  w <- rep(1 / nrow(z), nrow(z))
  for (i in 1:60) {
    e <- drop(z %*% b)
    w <- exp(e - max(e))
    w <- w / sum(w)
    g <- colSums(z * w)
    if (max(abs(g)) < 1e-10) break
    H <- crossprod(z * w, z) - tcrossprod(g)
    b <- b - solve(H + diag(1e-12, 2), g)
  }
  structure(w, ess = 1 / sum(w^2) / length(w), max = max(w), miss = max(abs(g * sc)))
}
