# The play engine on an invented pool of snaps (fixture only): the rules of the game must hold
# whatever is drawn. No network, no real plays.
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "backtest/play/measures.R", "backtest/play/gates.R")) source(file.path("..", "..", f))

fake_pool <- function(n = 12000L, seed = 4L) {
  set.seed(seed)
  half <- sample(1:2, n, TRUE)
  dn <- sample(1:4, n, TRUE, c(0.42, 0.32, 0.18, 0.08))
  yl <- sample(1:99, n, TRUE)
  dist <- pmin(yl, ifelse(dn == 1L, 10L, sample(1:14, n, TRUE)))
  clock <- sample(c(1:120, sample(121:1800, 600)), n, TRUE)
  cls <- ifelse(dn == 4L, ifelse(yl < 38, "fg", ifelse(yl < 50, sample(c("run", "pass"), n, TRUE), "punt")), sample(c("run", "pass"), n, TRUE, c(0.42, 0.58)))
  complete <- cls == "pass" & runif(n) < 0.65
  sack <- cls == "pass" & !complete & runif(n) < 0.18
  int <- cls == "pass" & !complete & !sack & runif(n) < 0.07
  gain <- ifelse(cls == "run", pmax(-4L, rpois(n, 4.4)), ifelse(complete, rpois(n, 10.5), ifelse(sack, -7L, 0L)))
  gain[!cls %in% c("run", "pass")] <- 0L
  gain <- pmin(pmax(gain, yl - 99L), yl)
  kind <- ifelse(cls == "fg", ifelse(runif(n) < 0.85, 2L, 3L), ifelse(cls == "punt", 4L, ifelse(int, 5L, ifelse(gain >= yl, 1L, ifelse(dn == 4L & gain < dist, 6L, 0L)))))
  on <- kind == 0L
  data.frame(game_id = "F", season = 2020L, week = rep(1:12, length.out = n), home = "HH", away = "AA", off = sample(c("AA", "HH"), n, TRUE), def = "x", half = half, qtr = 1L, clock = clock, dn = dn, dist = dist, yl = yl,
             lead = sample(-20:20, n, TRUE), to_off = sample(0:3, n, TRUE), to_def = sample(0:3, n, TRUE), cls = cls, yards = as.integer(gain), epa = gain / 6 - 0.8, sack = sack, complete = complete, scramble = cls == "run" & runif(n) < 0.05,
             int = int, air = ifelse(cls == "pass", sample(-3:30, n, TRUE), NA), passer = ifelse(cls == "pass", "qb", NA), target = ifelse(cls == "pass" & !sack, sample(c("w1", "w2", "t1"), n, TRUE, c(0.5, 0.3, 0.2)), NA),
             rusher = ifelse(cls == "run", sample(c("r1", "r2"), n, TRUE, c(0.7, 0.3)), NA), scorer = NA, el = ifelse(complete | cls == "run", sample(20:42, n, TRUE), 6), kind = kind,
             adv = ifelse(on, gain, 0L), first = on & gain >= dist, again = FALSE, next_yl = ifelse(kind %in% 3:6, pmin(99L, pmax(1L, 100L - yl + ifelse(kind == 4L, 42L, 0L))), NA), touchback = FALSE, usable = TRUE,
             used_off = 0L, used_def = 0L, stringsAsFactors = FALSE)
}
fake_kicks <- data.frame(season = 2020L, half = rep(1:2, 60), clock = 1000, lead = rep(c(3, -3), 60), el = 5, start = 75, kept = FALSE, td = rep(c(TRUE, rep(FALSE, 59)), 2), ok = TRUE)
fake_tries <- data.frame(season = 2020L, late = rep(c(TRUE, FALSE), 40), lead = rep(-9:10, 4), two = rep(c(TRUE, FALSE, FALSE, FALSE), 20), good = rep(c(TRUE, TRUE, FALSE, TRUE), 20))
tab <- pe_tables(fake_pool(), fake_kicks, fake_tries)

test_that("the books balance in every game", {
  set.seed(1)
  r <- pe_play(tab, rep(0.1, 400), rep(-0.1, 400))
  bad <- pg_integrity_counts(r)
  expect_equal(unname(bad), rep(0, length(bad)), info = paste(names(bad)[bad > 0], collapse = ", "))
  expect_gt(sum(r$ledger[, "return_td"]), 0)      # the fixture's kickoffs do come back sometimes
  expect_true(all(r$points >= 0))
  expect_equal(sort(unique(r$snaps$game)), 1:400)
})

test_that("the balance check notices a broken book", {
  set.seed(1)
  r <- pe_play(tab, rep(0, 20), rep(0, 20))
  r$snaps$clock[5] <- r$snaps$clock[4] + 30
  r$snaps$dn[9] <- 5L
  r$points[3, 1] <- r$points[3, 1] + 1L
  r$snaps$kind[which(r$snaps$kind == 2L)[1]] <- 3L
  bad <- pg_integrity_counts(r)
  expect_gt(bad[["clock_backwards"]], 0)
  expect_equal(bad[["fifth_down"]], 1)
  expect_equal(bad[["points_match_scoring_plays"]], 1)
  expect_equal(bad[["scoring_plays_are_all_shown"]], 1)
})

test_that("strength moves points for the team that has it, and never the choice to pass", {
  set.seed(2)
  even <- pe_play(tab, rep(0, 1500), rep(0, 1500))
  tilt <- pe_play(tab, rep(0, 1500), rep(0.4, 1500))
  home <- function(r) mean(rowSums(r$points[, 5:8]))
  away <- function(r) mean(rowSums(r$points[, 1:4]))
  expect_gt(home(tilt), home(even) + 3)
  expect_lt(abs(away(tilt) - away(even)), (home(tilt) - home(even)) / 2)   # the other side feels only field position and clock
  pass <- function(r) { s <- r$snaps[r$snaps$off == 2L & r$snaps$cls %in% c("run", "pass") & r$snaps$dn < 4L, ]; mean(s$cls == "pass") }
  expect_lt(abs(pass(tilt) - pass(even)), 0.02)
})

test_that("a pool team's own strength is taken out before a new one is put in", {
  p <- fake_pool()
  plain <- pe_tables(p, fake_kicks, fake_tries)
  strong <- pe_tables(p, fake_kicks, fake_tries, strength = 0.2)
  expect_equal(pe_weights_for(strong, 0.2)[[8]]$cum, pe_weights_for(plain, 0)[[8]]$cum)
})

test_that("the solver finds strengths whose average points match", {
  set.seed(3)
  curve <- pe_points_curve(tab, seq(-0.4, 0.4, length.out = 5), n = 400L)
  p <- curve(c(-0.1, 0.2), c(0.15, 0))
  s <- pe_solve(curve, p[, 1], p[, 2])
  expect_equal(s$away, c(-0.1, 0.2), tolerance = 1e-4)
  expect_equal(s$home, c(0.15, 0), tolerance = 1e-4)
})

test_that("weights land on the target margin and total and report how hard they worked", {
  set.seed(5)
  a <- rpois(4000, 21); h <- rpois(4000, 23)
  w <- pe_weights(a, h, 3.5, 46)
  expect_equal(sum(w), 1)
  expect_equal(sum(w * (h - a)), 3.5, tolerance = 1e-8)
  expect_equal(sum(w * (h + a)), 46, tolerance = 1e-8)
  expect_gt(attr(w, "ess"), 0.8)
  expect_lt(attr(pe_weights(a, h, 17, 60), "ess"), 0.2)
})

test_that("a game can start from any moment, and a finished lead stays won", {
  set.seed(6)
  now <- data.frame(half = 2L, clock = 4, off = 2L, dn = 1L, dist = 10L, yl = 75L, away = 10L, home = 34L, to_away = 0L, to_home = 3L, second = 1L)[rep(1, 200), ]
  r <- pe_play(tab, rep(0, 200), rep(0, 200), start = now, log = FALSE)
  expect_true(all(34 + rowSums(r$points[, 5:8]) > 10 + rowSums(r$points[, 1:4])))
})

test_that("every target and carry goes to one player and yards add up", {
  set.seed(7)
  r <- pe_play(tab, rep(0, 300), rep(0, 300))
  s <- r$snaps
  s$sim <- s$game
  real <- fake_pool()
  use <- list(away = py_usage(real, "AA", 13L), home = py_usage(real, "HH", 13L))
  expect_equal(sum(use$away$target$share), 1)
  n <- py_name(s, 300, use)
  thrown <- n$cls == "pass" & !n$sack & n$aimed
  expect_true(all(n$player[thrown] %in% c("w1", "w2", "t1", NA)))
  expect_equal(mean(n$player[thrown & n$off == 1L] %in% "w1"), use$away$target$share[use$away$target$id %in% "w1"], tolerance = 0.03)
  got <- n[n$complete & n$off == 1L, ]
  by_player <- tapply(got$yards, ifelse(is.na(got$player), "other", got$player), sum)
  expect_equal(sum(by_player), sum(got$yards))
})

test_that("usage reads only earlier weeks", {
  real <- fake_pool()
  real$target[real$week == 5L & !is.na(real$target)] <- "new"
  expect_false("new" %in% py_usage(real, "AA", 5L)$target$id)
  expect_true("new" %in% py_usage(real, "AA", 6L)$target$id)
  expect_null(py_usage(real, "AA", 1L))
})

test_that("the ranked probability score and the classifier behave", {
  expect_equal(pg_rps(rbind(c(0, 1, 0)), 1), 0)
  expect_equal(pg_rps(rbind(c(0.5, 0.5, 0)), 0), 0.25)
  expect_equal(pg_auc(c(1, 2, 3, 4), c(0, 0, 1, 1)), 1)
  set.seed(8)
  r <- pe_play(tab, rep(0, 200), rep(0, 200))
  d <- pg_drives(r$snaps, r$snaps$game)
  a <- d[d$game <= 100, ]; b <- d[d$game > 100, ]
  expect_lt(abs(pg_classifier(a, b, 5L, 1L) - 0.5), 0.07)
  b$yards <- b$yards + 25
  expect_gt(pg_classifier(a, b, 5L, 1L), 0.7)
})

# --- version 2: what the failed 2023 test taught -------------------------------------------------

test_that("the response to strength is learned: an outcome that ignores team quality gets none", {
  set.seed(8)
  n <- 40000L
  games <- data.frame(game_id = sprintf("g%03d", 1:200), spread_line = rnorm(200, 0, 6), total_line = rnorm(200, 45, 4))
  p <- fake_pool(n)
  p$game_id <- rep(games$game_id, length.out = n); p$home <- "HH"; p$away <- "AA"
  g <- games[match(p$game_id, games$game_id), ]
  points <- (g$total_line + ifelse(p$off == "HH", 1, -1) * g$spread_line) / 2
  p$cls <- "pass"; p$sack <- FALSE; p$kind <- 0L; p$el <- 6
  good <- runif(n) < plogis((points - 22.5) / 8)
  lost <- runif(n) < 0.05                                      # turnovers have nothing to do with the team
  p$epa <- ifelse(lost, -4, ifelse(good, 1, -0.6)); p$kind[lost] <- 5L
  r <- pe_response(p, games)
  mean_of <- function(x) mean(r[p$usable & x])
  expect_gt(mean_of(good & !lost) - mean_of(!good & !lost), 1)
  expect_lt(abs(mean_of(lost) - mean_of(!lost)), 0.35)
  # without lines the capped expected points stand in, as in version 1
  expect_equal(range(pe_response(p, NULL)), c(-4, 1))
  expect_error(pe_response(p, games[1:10, ]), "no closing line")
})

test_that("teams expected to score more also snap sooner, when the pool says so", {
  set.seed(9)
  n <- 40000L
  games <- data.frame(game_id = sprintf("g%03d", 1:200), spread_line = 0, total_line = rnorm(200, 45, 4))
  p <- fake_pool(n)
  p$game_id <- rep(games$game_id, length.out = n); p$home <- "HH"; p$away <- "AA"
  g <- games[match(p$game_id, games$game_id), ]
  p$cls <- "run"; p$sack <- FALSE; p$kind <- 0L; p$epa <- rnorm(n); p$half <- 1L; p$clock <- 1000; p$lead <- 0L
  p$el <- pmax(16, 36 - (g$total_line - 45) + rnorm(n, 0, 5))
  r <- pe_response(p, games)
  expect_gt(mean(r[p$usable & p$el < 32]), mean(r[p$usable & p$el > 40]))
})

test_that("late in a game a field goal that cannot help is never drawn for a team that needs a touchdown", {
  at <- function(lead, clock) pe_keys(2L, clock, 4L, 5L, 20L, lead, 2L, 2L)
  for (clock in c(250, 90, 30)) {
    helps <- at(-10L, clock); useless <- at(-14L, clock)
    expect_false(any(helps == useless), info = paste("down 10 and down 14 with", clock))
    expect_false(any(at(-2L, clock) == at(-6L, clock)), info = paste("down 2 and down 6 with", clock))
    expect_false(any(at(-2L, clock) == at(5L, clock)), info = paste("down 2 and up 5 with", clock))
  }
})

test_that("a snap that left time on its own clock does not end the half here", {
  tab <- pe_tables(fake_pool(), fake_kicks, fake_tries)
  tab$p$el[] <- pmin(tab$p$clock - 2, 30)                      # every real snap left two seconds or more
  tab$p$kind[tab$p$kind == 9L] <- 0L
  set.seed(2)
  z <- pe_run(tab, 0, rep(1L, 300), rep(1L, 300))$snaps
  expect_false(any(z$kind == 9L & z$clock > 8 & z$cls %in% c("run", "pass")))
})

# --- found in review before the retry --------------------------------------------------------------

test_that("a punt that ended a real half is still a punt when there is time left, never a turnover on downs", {
  tab <- pe_tables(fake_pool(), fake_kicks, fake_tries)
  punt <- tab$cls == match("punt", PP_CLASSES)
  tab$p$kind[punt] <- 9L; tab$p$clock[punt] <- 1; tab$p$el[punt] <- 1; tab$p$next_yl[punt] <- NA
  set.seed(4)
  s <- pe_run(tab, 0, rep(1L, 200), rep(1L, 200))$snaps
  p <- s$cls == "punt"
  expect_gt(sum(p), 200)
  expect_false(any(s$kind[p] == 6L))
  nxt <- which(p & s$kind == 4L & c(s$game[-1] == s$game[-nrow(s)] & s$half[-1] == s$half[-nrow(s)], FALSE))
  expect_true(all(s$off[nxt + 1L] != s$off[nxt]))
  # the ball moved about as far as the pool's punts do, or came out to the 20
  expect_true(all(s$yl[nxt + 1L] == pmin(99L, ifelse(s$yl[nxt] - tab$punt_net <= 0, 80L, 100L - s$yl[nxt] + tab$punt_net))))
})

test_that("a five-yard penalty that converted third and four does not convert third and ten", {
  p <- fake_pool()
  third <- p$dn == 3L & p$dist >= 4L & p$dist <= 10L & p$yl > 20
  p$cls[third] <- "penalty"; p$dist[third] <- 4L; p$kind[third] <- 0L; p$adv[third] <- 5L; p$yards[third] <- 0L; p$first[third] <- TRUE; p$again[third] <- FALSE; p$epa[third] <- 0
  p$sack[third] <- p$complete[third] <- p$scramble[third] <- p$int[third] <- FALSE
  tab <- pe_tables(p, fake_kicks, fake_tries)
  start <- data.frame(half = 1L, clock = 1000, off = 1L, dn = 3L, dist = rep(c(10L, 4L), each = 200), yl = 50L, away = 0L, home = 0L, to_away = 3L, to_home = 3L, second = 1L)
  set.seed(5)
  s <- pe_run(tab, 0, rep(1L, 400), rep(1L, 400), start = start)$snaps
  one <- s[!duplicated(s$game), ]; two <- s[duplicated(s$game) & !duplicated(paste(s$game, duplicated(s$game))), ]
  flag <- one$cls == "penalty"
  expect_gt(sum(flag & one$dist == 10L), 50)
  expect_false(any(one$first[flag & one$dist == 10L]))
  expect_true(all(one$first[flag & one$dist == 4L]))
  after <- two[match(one$game[flag & one$dist == 10L], two$game), ]
  expect_true(all(after$dn == 3L & after$dist == 5L))          # the down is played again, five yards closer
})

test_that("the snap that ends a half never counts as a first down", {
  set.seed(6)
  s <- pe_run(pe_tables(fake_pool(), fake_kicks, fake_tries), 0, rep(1L, 400), rep(1L, 400))$snaps
  expect_gt(sum(s$kind == 9L), 100)
  expect_false(any(s$first[s$kind == 9L]))
})

test_that("the box score check can fail: named catches must add up to the team's passing yards", {
  s <- data.frame(sim = c(1, 1, 1, 2), off = c(1L, 1L, 2L, 1L), cls = "pass", complete = c(TRUE, FALSE, TRUE, TRUE), sack = FALSE, scramble = FALSE, yards = c(12, 0, 7, 30),
                  player = c("w1", "w2", NA, "w1"), passer = c("q1", "q1", "q2", "q1"), stringsAsFactors = FALSE)
  expect_equal(pg_box_errors(s), 0)
  bad <- s; bad$passer[1] <- NA
  expect_equal(pg_box_errors(bad), 1)
  bad <- s; bad$complete[4] <- FALSE                            # thirty yards nobody caught
  expect_equal(pg_box_errors(bad), 1)
})
