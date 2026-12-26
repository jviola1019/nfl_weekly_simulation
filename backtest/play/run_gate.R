# =============================================================================
# FILE: backtest/play/run_gate.R
# PURPOSE: Run nfl_play_realism_v1 on one season.
# USAGE:   Rscript backtest/play/run_gate.R <raw_dir> <season> <build seasons, comma separated> <out_dir> [games to simulate per matchup]
#          raw_dir holds nflverse play_by_play_<season>.rds files and games.csv
# The window file says which seasons may be used; anything else stops the run.
# =============================================================================
args <- commandArgs(TRUE)
stopifnot(length(args) >= 4)
raw_dir <- args[1]; season <- as.integer(args[2]); build <- as.integer(strsplit(args[3], ",")[[1]]); out_dir <- args[4]
cfg <- jsonlite::fromJSON("backtest/eval_windows/nfl_play_realism_v1.json", simplifyVector = TRUE)
N <- if (length(args) >= 5) as.integer(args[5]) else cfg$simulations$raw_per_game
allowed <- list(develop = list(cfg$windows$develop$check, cfg$windows$develop$build), test = list(cfg$windows$test$season, cfg$windows$build$seasons),
                retry = list(cfg$windows$retry$season, cfg$windows$build$seasons))
stage <- names(allowed)[vapply(allowed, function(x) season == x[[1]] && setequal(build, x[[2]]), logical(1))]
if (length(stage) != 1L) stop("run_gate: season ", season, " built on ", args[3], " is not a window of nfl_play_realism_v1", call. = FALSE)
if (stage == "retry" && !file.exists(file.path(out_dir, sprintf("result_%d.json", cfg$windows$test$season)))) stop("run_gate: the retry needs a recorded failure first", call. = FALSE)
result_file <- file.path(out_dir, sprintf("result_%d.json", season))
if (stage != "develop" && file.exists(result_file)) stop("run_gate: ", result_file, " exists. The test runs once.", call. = FALSE)
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "backtest/play/measures.R", "backtest/play/gates.R")) source(f)
seed <- cfg$simulations$seed
say <- function(...) cat(format(Sys.time(), "%H:%M:%S"), ..., "\n")

# --- data -------------------------------------------------------------------------------------
read_pbp <- function(y) as.data.frame(readRDS(file.path(raw_dir, sprintf("play_by_play_%d.rds", y))))
lines <- utils::read.csv(file.path(raw_dir, "games.csv"))
lines <- lines[lines$game_type == "REG" & lines$season %in% c(build, season), ]
pool <- lapply(build, function(y) { d <- read_pbp(y); list(plays = pp_frame(d), kicks = pp_kicks(d), tries = pp_tries(d)) })
bind <- function(x) do.call(rbind, lapply(pool, `[[`, x))
plays <- bind("plays"); kicks <- bind("kicks"); tries <- bind("tries")
d <- read_pbp(season)
real <- pp_frame(d)
real$game <- real$game_id
rq <- pm_quarter_points(d)
real_sums <- pm_game_sums(real, rq$home + rq$away)
G <- lines[match(rownames(real_sums), lines$game_id), ]
stopifnot(!anyNA(G$spread_line), !anyNA(G$total_line))
away_pts <- (G$total_line - G$spread_line) / 2
home_pts <- (G$total_line + G$spread_line) / 2
say(stage, season, nrow(G), "games; built on", args[3], nrow(plays), "snaps")

# --- the engine -------------------------------------------------------------------------------
set.seed(seed)
grid <- seq(-0.4, 0.5, length.out = 7)
first_pass <- pe_tables(plays, kicks, tries, lines = lines)
own <- pe_real_strengths(plays, lines, pe_points_curve(first_pass, grid, n = 1000L))
tab <- pe_tables(plays, kicks, tries, strength = own, lines = lines)
curve <- pe_points_curve(tab, grid, n = 1500L)
st <- pe_solve(curve, away_pts, home_pts)
say("strengths", paste(round(stats::quantile(c(st$away, st$home)), 2), collapse = " "), "largest miss", signif(max(st$miss), 2))

# --- games ------------------------------------------------------------------------------------
m <- nrow(G)
sims <- raws <- list(); bad <- 0; box <- 0; weight <- data.frame(ess = numeric(m), max = numeric(m)); quarter <- vector("list", m); drives <- vector("list", m); margins <- list(); score_rows <- list(); levels <- numeric(PE_LEVELS)
usage_ok <- 0L
real_td <- real[real$kind == 1L & !is.na(real$scorer), ]
first_td <- local({
  t <- d[d$season_type == "REG" & !is.na(d$touchdown) & d$touchdown == 1, c("game_id", "play_id", "td_player_id")]
  t <- t[order(t$game_id, t$play_id), ]
  t[!duplicated(t$game_id), ]
})
# touchdown rate of a player with a recent touch, from the building seasons
base_rate <- local({
  u <- unique(rbind(data.frame(s = plays$season, g = plays$game_id, id = plays$target), data.frame(s = plays$season, g = plays$game_id, id = plays$rusher)))
  u <- u[!is.na(u$id), ]
  sum(!is.na(plays$scorer)) / nrow(u)
})
for (b in split(seq_len(m), ceiling(seq_len(m) / 12))) {
  r <- pe_play(tab, st$away[rep(b, each = N)], st$home[rep(b, each = N)])
  s <- r$snaps
  a <- rowSums(r$points[, 1:4]); h <- rowSums(r$points[, 5:8])
  gi <- rep(b, each = N)
  w <- numeric(length(gi))
  for (j in seq_along(b)) {
    i <- (j - 1L) * N + seq_len(N)
    x <- pe_weights(a[i], h[i], G$spread_line[b[j]], G$total_line[b[j]])
    w[i] <- x
    weight[b[j], ] <- c(attr(x, "ess"), attr(x, "max"))
  }
  q <- r$points[, 1:4] + r$points[, 5:8]
  rownames(q) <- seq_len(nrow(q))
  sums <- pm_game_sums(s, q)
  sims[[length(sims) + 1L]] <- rowsum(sums * w, gi); raws[[length(raws) + 1L]] <- rowsum(sums / N, gi)
  bad <- bad + pg_integrity_counts(r)
  levels <- levels + tabulate(s$level, PE_LEVELS)
  margins[[length(margins) + 1L]] <- data.frame(margin = h - a, w = w)
  part <- cbind(r$points, a1 = rowSums(r$points[, 1:2]), a2 = rowSums(r$points[, 3:4]), h1 = rowSums(r$points[, 5:6]), h2 = rowSums(r$points[, 7:8]))
  for (j in seq_along(b)) {
    i <- (j - 1L) * N + seq_len(N)
    quarter[[b[j]]] <- t(apply(part[i, ], 2, function(v) as.numeric(rowsum(c(w[i], numeric(71)), c(pmin(v, 70), 0:70))[, 1])))
    pick <- sample(i, 1, prob = w[i])
    drives[[b[j]]] <- pg_drives(s[s$game == pick, ], G$game_id[b[j]])
    wk <- G$week[b[j]]
    if (wk >= cfg$gates$scorers$first_week) {
      us <- list(away = py_usage(real, G$away_team[b[j]], wk), home = py_usage(real, G$home_team[b[j]], wk))
      if (is.null(us$away) || is.null(us$home)) next
      usage_ok <- usage_ok + 1L
      mine <- s[s$game > (j - 1L) * N & s$game <= j * N, ]
      mine$sim <- mine$game - (j - 1L) * N
      mine <- py_name(mine, N, us)
      # a team's receiving yards, player by player and everyone else, are its passing yards
      caught <- mine[mine$cls == "pass" & mine$complete, ]
      by_player <- rowsum(caught$yards, paste(caught$off, ifelse(is.na(caught$player), "other", caught$player)))
      box <- box + sum(is.na(caught$passer)) + (sum(by_player) != sum(caught$yards))
      wi <- w[i]
      td <- mine[mine$kind == 1L | mine$kind == 7L, c("sim", "kind", "player")]
      own_td <- td[td$kind == 1L, ]
      any_td <- unique(own_td[!is.na(own_td$player), c("sim", "player")])
      p_any <- tapply(wi[any_td$sim], any_td$player, sum)
      ft <- td[!duplicated(td$sim), ]
      ft$player[is.na(ft$player) | ft$kind == 7L] <- "other"
      p_first <- tapply(wi[ft$sim], ft$player, sum)
      ids <- unique(c(us$away$target$id, us$away$carry$id, us$away$passer, us$home$target$id, us$home$carry$id, us$home$passer))
      ids <- ids[!is.na(ids)]
      team <- ifelse(ids %in% c(us$away$target$id, us$away$carry$id, us$away$passer), 1L, 2L)
      before <- real[real$week < wk, ]
      games_of <- vapply(ids, function(x) length(unique(before$week[(before$target %in% x) | (before$rusher %in% x) | (before$passer %in% x)])), integer(1))
      tds_of <- vapply(ids, function(x) sum(before$scorer %in% x), integer(1))
      rate <- (tds_of + 4 * base_rate) / (games_of + 4) * c(away_pts[b[j]], home_pts[b[j]])[team] / 22.5
      seen <- real_td$scorer[real_td$game_id == G$game_id[b[j]]]
      fr <- first_td$td_player_id[match(G$game_id[b[j]], first_td$game_id)]
      get <- function(v, k) { z <- v[k]; z[is.na(z)] <- 0; unname(z) }
      # first touchdown: the baseline shares 0.93 of the chance among listed players in proportion to their rates
      score_rows[[length(score_rows) + 1L]] <- data.frame(
        game = G$game_id[b[j]], id = c(ids, "other"), p = c(get(p_any, ids), NA), base = c(1 - exp(-rate), NA), y = c(ids %in% seen, NA),
        first = c(get(p_first, ids), 1 - sum(get(p_first, ids))), first_base = c(0.93 * rate / sum(rate), 0.07), first_y = c(ids %in% fr, !(fr %in% ids)), stringsAsFactors = FALSE)
    }
  }
  say("games", max(b), "of", m)
}
sims <- do.call(rbind, sims); raws <- do.call(rbind, raws)
rownames(sims) <- rownames(raws) <- rownames(real_sums)
R <- list()
bad <- c(bad, player_yards_are_team_yards = box)
R$integrity <- pg_row(1L, names(bad), bad, 0, bad == 0)
gw <- cfg$gates$weighting
R$weights <- rbind(pg_row(2L, "games_with_enough_effective_sims", mean(weight$ess >= gw$min_ess_share), gw$share_of_games, mean(weight$ess >= gw$min_ess_share) >= gw$share_of_games),
                   pg_row(2L, "games_without_a_heavy_sim", mean(weight$max <= gw$max_weight), gw$share_of_games, mean(weight$max <= gw$max_weight) >= gw$share_of_games))
R$rates <- pg_rates(sims, raws, real_sums, cfg)

# --- quarters ---------------------------------------------------------------------------------
hist_points <- do.call(rbind, lapply(build, function(y) {
  q <- pm_quarter_points(read_pbp(y)); g <- lines[match(rownames(q$home), lines$game_id), ]
  rbind(cbind(implied = (g$total_line - g$spread_line) / 2, q$away), cbind(implied = (g$total_line + g$spread_line) / 2, q$home))
}))
six <- function(x) cbind(x, x[, 1] + x[, 2], x[, 3] + x[, 4])
hist6 <- six(hist_points[, 2:5])
rps <- do.call(rbind, lapply(seq_len(m), function(g) {
  act <- rbind(six(rq$away[g, , drop = FALSE]), six(rq$home[g, , drop = FALSE]))
  model <- quarter[[g]][c(1:4, 9:10, 5:8, 11:12), ]
  do.call(rbind, lapply(1:2, function(t) {
    near <- order(abs(hist_points[, 1] - c(away_pts[g], home_pts[g])[t]))[seq_len(cfg$gates$quarters$neighbours)]
    base <- t(vapply(1:6, function(k) tabulate(pmin(hist6[near, k], 70) + 1L, 71) / length(near), numeric(71)))
    y <- pmin(act[t, ], 70)
    data.frame(game = g, model = pg_rps(model[(t - 1L) * 6L + 1:6, ], y), base = pg_rps(base, y))
  }))
}))
k <- pg_skill(rps$model, rps$base, rps$game, cfg)
R$quarters <- pg_row(4L, "quarter_and_half_points_skill", k[["value"]], cfg$gates$quarters$rps_skill_floor, k[["low"]] >= cfg$gates$quarters$rps_skill_floor, k[["low"]], k[["high"]])

# --- live chances -----------------------------------------------------------------------------
say("live chances")
result <- lines[match(real$game_id, lines$game_id), c("home_score", "away_score")]
opening <- real[!duplicated(real$game_id), c("game_id", "off", "home")]
set.seed(seed + 5L)
usable <- which(real$usable & real$half < 3L & real$clock > 0)
pick <- unlist(lapply(split(usable, real$game_id[usable]), function(i) sample(i, min(length(i), cfg$simulations$live_snaps_per_game))))
x <- real[pick, ]
gx <- match(x$game_id, G$game_id)
off <- ifelse(x$off == x$home, 2L, 1L)
opener <- opening[match(x$game_id, opening$game_id), ]
L <- cfg$simulations$live_per_snap
start <- data.frame(half = x$half, clock = x$clock, off = off, dn = x$dn, dist = pmin(x$dist, x$yl), yl = x$yl, away = 40L + ifelse(off == 1L, x$lead, 0L), home = 40L + ifelse(off == 2L, x$lead, 0L),
                    to_away = ifelse(off == 1L, x$to_off, x$to_def), to_home = ifelse(off == 2L, x$to_off, x$to_def), second = ifelse(opener$off == opener$home, 1L, 2L))
e <- rep(seq_len(nrow(x)), each = L)
p_live <- numeric(nrow(x))
for (c0 in split(seq_len(nrow(x)), ceiling(seq_len(nrow(x)) / 400))) {
  i <- rep(c0, each = L)
  z <- pe_play(tab, st$away[gx[i]], st$home[gx[i]], start = start[i, ], log = FALSE)
  dm <- start$home[i] - start$away[i] + rowSums(z$points[, 5:8]) - rowSums(z$points[, 1:4])
  p_live[c0] <- rowsum((dm > 0) + 0.5 * (dm == 0), i)[, 1] / L
}
stern <- function(p, ln) {
  h <- ifelse(p$off == p$home, 1, -1)
  left <- pmax(1, p$clock + ifelse(p$half == 1L, 1800, 0)) / 3600
  data.frame(z1 = h * p$lead / sqrt(left + 0.01), z2 = h * p$lead, z3 = ln$spread_line * sqrt(left), z4 = h * (100 - p$yl) / 100 * ifelse(left < 0.1, 1, 0.5), z5 = h * (100 - p$yl) / 100 / sqrt(left + 0.01))
}
train <- plays[plays$usable & plays$half < 3L & plays$clock > 0, ]
train <- train[sample.int(nrow(train), 60000), ]
tl <- lines[match(train$game_id, lines$game_id), ]
fit <- suppressWarnings(stats::glm(y ~ ., stats::quasibinomial(), cbind(stern(train, tl), y = (tl$home_score > tl$away_score) + 0.5 * (tl$home_score == tl$away_score))))
p_base <- suppressWarnings(stats::predict(fit, stern(x, G[gx, ]), type = "response"))
won <- (G$home_score[gx] > G$away_score[gx]) + 0.5 * (G$home_score[gx] == G$away_score[gx])
k <- pg_skill((p_live - won)^2, (p_base - won)^2, x$game_id, cfg)
sl <- pg_slope(p_live, won)
R$live <- rbind(pg_row(5L, "live_brier_skill", k[["value"]], cfg$gates$live$brier_skill_floor, k[["low"]] >= cfg$gates$live$brier_skill_floor, k[["low"]], k[["high"]]),
                pg_row(5L, "live_calibration_slope", sl, paste(cfg$gates$live$slope, collapse = " to "), sl >= cfg$gates$live$slope[1] && sl <= cfg$gates$live$slope[2]))

# --- touchdown scorers ------------------------------------------------------------------------
sr <- do.call(rbind, score_rows)
an <- sr[sr$id != "other", ]
k <- pg_skill((an$p - an$y)^2, (an$base - an$y)^2, an$game, cfg)
fs <- sr[sr$first_y, ]
kf <- pg_skill(-log(pmax(fs$first, 1e-4)), -log(pmax(fs$first_base, 1e-4)), fs$game, cfg)
ct <- rowsum(cbind(an$p, an$y), an$game)
set.seed(cfg$bootstrap$seed)
rt <- replicate(cfg$bootstrap$B, { w <- tabulate(sample.int(nrow(ct), nrow(ct), replace = TRUE), nrow(ct)); sum(ct[, 1] * w) / sum(ct[, 2] * w) - 1 })
rc <- stats::quantile(rt, c(0.05, 0.95), names = FALSE); cm <- cfg$gates$scorers$count_margin
R$scorers <- rbind(pg_row(6L, "anytime_brier_skill", k[["value"]], cfg$gates$scorers$brier_skill_floor, k[["low"]] >= cfg$gates$scorers$brier_skill_floor, k[["low"]], k[["high"]]),
                   pg_row(6L, "first_touchdown_log_skill", kf[["value"]], cfg$gates$scorers$first_td_skill_floor, kf[["low"]] >= cfg$gates$scorers$first_td_skill_floor, kf[["low"]], kf[["high"]]),
                   pg_row(6L, "scorers_expected_against_actual", sum(ct[, 1]) / sum(ct[, 2]) - 1, cm, rc[1] > -cm && rc[2] < cm, rc[1], rc[2]))

# --- drives -----------------------------------------------------------------------------------
auc <- pg_classifier(do.call(rbind, drives), pg_drives(real, real$game_id), cfg$gates$drives$folds, seed + 7L)
R$drives <- pg_row(7L, "drive_classifier_auc", auc, cfg$gates$drives$max_auc, auc <= cfg$gates$drives$max_auc)

# --- write ------------------------------------------------------------------------------------
gates <- do.call(rbind, R)
rownames(gates) <- NULL
mg <- do.call(rbind, margins); rm_ <- G$home_score - G$away_score
share <- function(f) c(simulated = sum(mg$w * f(mg$margin)) / sum(mg$w), real = mean(f(rm_)))
extra <- list(measures = data.frame(measure = names(PM_MEASURES), simulated = pm_values(sims), real = pm_values(real_sums), row.names = NULL),
              margins = rbind(by_3 = share(function(x) abs(x) == 3), by_7 = share(function(x) abs(x) == 7), by_1_to_8 = share(function(x) x != 0 & abs(x) <= 8), by_21_or_more = share(function(x) abs(x) >= 21)),
              levels = levels / sum(levels), live = data.frame(p = p_live, base = p_base, won = won))
git <- tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA_character_)
dirty <- tryCatch(length(system("git status --porcelain --untracked-files=no", intern = TRUE)) > 0, error = function(e) NA)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
files <- c(sprintf("play_by_play_%d.rds", c(build, season)), "games.csv")
jsonlite::write_json(list(protocol_id = cfg$protocol_id, stage = stage, season = season, build = build, sims_per_game = N, git_sha = git, dirty = dirty, run_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                          games = m, scorer_games = usage_ok, passed = all(gates$pass), gates = gates, measures = extra$measures, margins = as.data.frame(extra$margins), levels = extra$levels,
                          data_md5 = as.list(tools::md5sum(stats::setNames(file.path(raw_dir, files), files)))),
                     if (stage == "develop") file.path(out_dir, sprintf("develop_%d.json", season)) else result_file, auto_unbox = TRUE, digits = 6, pretty = TRUE, na = "null")
saveRDS(list(gates = gates, extra = extra, scorers = sr, weight = weight), file.path(tempdir(), "gate.rds"))
g <- gates
g[c("value", "low", "high")] <- lapply(g[c("value", "low", "high")], round, 3)
print(g, row.names = FALSE)
print(round(extra$margins, 3)); print(round(extra$levels, 3))
say(if (all(gates$pass)) "PASSED every gate" else paste("FAILED:", paste(gates$check[!gates$pass], collapse = ", ")))
