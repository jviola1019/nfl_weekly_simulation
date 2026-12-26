# =============================================================================
# Invented snaps for tests and the web fixture. NOT real plays and never a data source:
# every down, gain and clock value below is made up by a formula, so the play engine and
# the screens can be tested without the network.
# =============================================================================

pf_pool <- function(n = 12000L, seed = 4L) {
  set.seed(seed)
  half <- sample(1:2, n, TRUE)
  dn <- sample(1:4, n, TRUE, c(0.42, 0.32, 0.18, 0.08))
  yl <- sample(1:99, n, TRUE)
  dist <- pmin(yl, ifelse(dn == 1L, 10L, sample(1:14, n, TRUE)))
  clock <- sample(c(1:120, sample(121:1800, 600)), n, TRUE)
  cls <- ifelse(dn == 4L, ifelse(yl < 38, "fg", ifelse(yl < 50, sample(c("run", "pass"), n, TRUE), "punt")), sample(c("run", "pass"), n, TRUE, c(0.42, 0.58)))
  complete <- cls == "pass" & stats::runif(n) < 0.63
  sack <- cls == "pass" & !complete & stats::runif(n) < 0.18
  int <- cls == "pass" & !complete & !sack & stats::runif(n) < 0.07
  gain <- ifelse(cls == "run", pmax(-4L, stats::rpois(n, 4.2)), ifelse(complete, stats::rpois(n, 10), ifelse(sack, -7L, 0L)))
  gain[!cls %in% c("run", "pass")] <- 0L
  gain <- pmin(pmax(gain, yl - 99L), yl)
  kind <- ifelse(cls == "fg", ifelse(stats::runif(n) < 0.85, 2L, 3L), ifelse(cls == "punt", 4L, ifelse(int, 5L, ifelse(gain >= yl, 1L, ifelse(dn == 4L & gain < dist, 6L, 0L)))))
  on <- kind == 0L
  data.frame(game_id = "F", season = 2020L, week = rep(1:12, length.out = n), home = "HH", away = "AA", off = sample(c("AA", "HH"), n, TRUE), def = "x", half = half, qtr = 1L, clock = clock, dn = dn, dist = dist, yl = yl,
             lead = sample(-20:20, n, TRUE), to_off = sample(0:3, n, TRUE), to_def = sample(0:3, n, TRUE), cls = cls, yards = as.integer(gain), epa = gain / 6 - 0.8, sack = sack, complete = complete,
             scramble = cls == "run" & stats::runif(n) < 0.05, int = int, air = ifelse(cls == "pass", sample(-3:30, n, TRUE), NA), passer = ifelse(cls == "pass", "qb", NA),
             target = ifelse(cls == "pass" & !sack, sample(c("w1", "w2", "t1"), n, TRUE, c(0.5, 0.3, 0.2)), NA), rusher = ifelse(cls == "run", sample(c("r1", "r2"), n, TRUE, c(0.7, 0.3)), NA), scorer = NA,
             el = ifelse(complete | cls == "run", sample(20:42, n, TRUE), 6), kind = kind, adv = ifelse(on, gain, 0L), first = on & gain >= dist, again = FALSE,
             next_yl = ifelse(kind %in% 3:6, pmin(99L, pmax(1L, 100L - yl + ifelse(kind == 4L, 42L, 0L))), NA), touchback = FALSE, usable = TRUE, used_off = 0L, used_def = 0L, stringsAsFactors = FALSE)
}
pf_kicks <- function() data.frame(season = 2020L, half = rep(1:2, 60), clock = 1000, lead = rep(c(3, -3), 60), el = 5, start = 75, kept = FALSE, td = rep(c(TRUE, rep(FALSE, 59)), 2), ok = TRUE)
pf_tries <- function() data.frame(season = 2020L, late = rep(c(TRUE, FALSE), 40), lead = rep(-9:10, 4), two = rep(c(TRUE, FALSE, FALSE, FALSE), 20), good = rep(c(TRUE, TRUE, FALSE, TRUE), 20))
pf_tables <- function() pe_tables(pf_pool(), pf_kicks(), pf_tries())

# Shares for an invented team: a passer, a runner and a receiver named by the caller
pf_usage <- function(passer, runner, receiver) {
  air <- as.data.frame(as.list(stats::setNames(rep(1, 4), paste0("air", 0:3))))
  list(passer = passer,
       target = cbind(data.frame(id = c(receiver, runner, NA), share = c(0.5, 0.2, 0.3), near = 1, stringsAsFactors = FALSE), air),
       carry = data.frame(id = c(runner, passer, NA), share = c(0.7, 0.1, 0.2), near = 1, stringsAsFactors = FALSE))
}
