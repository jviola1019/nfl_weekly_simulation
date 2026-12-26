# =============================================================================
# FILE: backtest/play/run_scorers.R
# PURPOSE: Run nfl_play_scorers_v1: first and anytime touchdown scorers, once on 2024.
# USAGE:   Rscript backtest/play/run_scorers.R <raw_dir> <develop|test> <out_dir> [games to simulate per matchup]
#          raw_dir holds nflverse play_by_play_<season>.rds files and games.csv
# =============================================================================
args <- commandArgs(TRUE)
stopifnot(length(args) >= 3, args[2] %in% c("develop", "test"))
raw_dir <- args[1]; stage <- args[2]; out_dir <- args[3]
cfg <- jsonlite::fromJSON("backtest/eval_windows/nfl_play_scorers_v1.json")
season <- cfg$windows[[stage]]$season; build <- cfg$windows[[stage]]$build
N <- if (length(args) >= 4) as.integer(args[4]) else cfg$simulations$raw_per_game
result_file <- file.path(out_dir, sprintf("%s_%d.json", if (stage == "test") "result" else "develop", season))
git <- function(...) suppressWarnings(tryCatch(system2("git", c(...), stdout = TRUE, stderr = FALSE), error = function(e) character()))
sha <- git("rev-parse", "HEAD")
dirty <- length(git("status", "--porcelain", "--untracked-files=no")) > 0
if (stage == "test") {
  if (file.exists(result_file)) stop("run_scorers: ", result_file, " exists. The test runs once.", call. = FALSE)
  if (length(sha) != 1L || dirty) stop("run_scorers: the test runs only from a clean commit, which its result names", call. = FALSE)
  if (N != cfg$simulations$raw_per_game) stop("run_scorers: the test uses the protocol's number of games", call. = FALSE)
}
for (f in c("R/play_pool.R", "R/play_engine.R", "R/play_players.R", "backtest/play/gates.R")) source(f)
say <- function(...) cat(format(Sys.time(), "%H:%M:%S"), ..., "\n")

read_pbp <- function(y) as.data.frame(readRDS(file.path(raw_dir, sprintf("play_by_play_%d.rds", y))))
lines <- utils::read.csv(file.path(raw_dir, "games.csv"))
lines <- lines[lines$game_type == "REG" & lines$season %in% c(build, season), ]
pool <- lapply(build, function(y) { d <- read_pbp(y); list(plays = pp_frame(d), kicks = pp_kicks(d), tries = pp_tries(d)) })
bind <- function(x) do.call(rbind, lapply(pool, `[[`, x))
plays <- bind("plays"); kicks <- bind("kicks"); tries <- bind("tries")
d <- read_pbp(season)
real <- pp_frame(d)
G <- lines[lines$season == season & lines$week >= cfg$first_week & lines$game_id %in% real$game_id, ]
stopifnot(!anyNA(G$spread_line), !anyNA(G$total_line))
away_pts <- (G$total_line - G$spread_line) / 2
home_pts <- (G$total_line + G$spread_line) / 2
say(stage, season, nrow(G), "games; built on", paste(build, collapse = ", "), nrow(plays), "snaps")

set.seed(cfg$simulations$seed)
grid <- seq(-0.4, 0.5, length.out = 7)
own <- pe_real_strengths(plays, lines, pe_points_curve(pe_tables(plays, kicks, tries, lines = lines), grid, n = 1000L))
tab <- pe_tables(plays, kicks, tries, strength = own, lines = lines)
st <- pe_solve(pe_points_curve(tab, grid, n = 1500L), away_pts, home_pts)
say("strengths ready")

first_td <- local({
  t <- d[d$season_type == "REG" & !is.na(d$touchdown) & d$touchdown == 1, c("game_id", "play_id", "td_player_id")]
  t <- t[order(t$game_id, t$play_id), ]
  t[!duplicated(t$game_id), ]
})
# touchdowns a game of a player with a touch, from the building seasons
base_rate <- local({
  u <- unique(rbind(data.frame(g = plays$game_id, id = plays$target), data.frame(g = plays$game_id, id = plays$rusher)))
  sum(!is.na(plays$scorer)) / sum(!is.na(u$id))
})
get <- function(v, k) { z <- v[k]; z[is.na(z)] <- 0; unname(z) }
rows <- list(); weight <- list(); bad <- 0; box <- 0
for (g in seq_len(nrow(G))) {
  wk <- G$week[g]
  us <- list(away = py_usage(real, G$away_team[g], wk), home = py_usage(real, G$home_team[g], wk))
  if (is.null(us$away) || is.null(us$home)) next
  r <- pe_play(tab, rep(st$away[g], N), rep(st$home[g], N))
  w <- pe_weights(rowSums(r$points[, 1:4]), rowSums(r$points[, 5:8]), G$spread_line[g], G$total_line[g])
  weight[[length(weight) + 1L]] <- c(attr(w, "ess"), attr(w, "max"))
  bad <- bad + pg_integrity_counts(r)
  s <- r$snaps
  s$sim <- s$game
  s <- py_name(s, N, us)
  box <- box + pg_box_errors(s)
  td <- s[s$kind == 1L | s$kind == 7L, c("sim", "kind", "player")]
  any_td <- unique(td[td$kind == 1L & !is.na(td$player), c("sim", "player")])
  p_any <- tapply(w[any_td$sim], any_td$player, sum)
  ft <- td[!duplicated(td$sim), ]
  ft$player[is.na(ft$player) | ft$kind == 7L] <- "other"
  p_first <- tapply(w[ft$sim], ft$player, sum)
  list_of <- function(u) c(u$target$id, u$carry$id, u$passer)
  ids <- unique(c(list_of(us$away), list_of(us$home))); ids <- ids[!is.na(ids)]
  before <- real[real$week < wk, ]
  games_of <- vapply(ids, function(x) length(unique(before$week[(before$target %in% x) | (before$rusher %in% x) | (before$passer %in% x)])), integer(1))
  tds_of <- vapply(ids, function(x) sum(before$scorer %in% x), integer(1))
  rate <- (tds_of + 4 * base_rate) / (games_of + 4) * ifelse(ids %in% list_of(us$away), away_pts[g], home_pts[g]) / 22.5
  seen <- real$scorer[real$game_id == G$game_id[g] & real$kind == 1L & !is.na(real$scorer)]
  fr <- first_td$td_player_id[match(G$game_id[g], first_td$game_id)]
  rows[[length(rows) + 1L]] <- data.frame(
    game = G$game_id[g], id = c(ids, "other"), p = c(get(p_any, ids), NA), base = c(1 - exp(-rate), NA), y = c(ids %in% seen, NA),
    first = c(get(p_first, ids), 1 - sum(get(p_first, ids))), first_base = c(0.93 * rate / sum(rate), 0.07), first_y = c(ids %in% fr, !(fr %in% ids)), stringsAsFactors = FALSE)
  if (g %% 20 == 0) say("games", g, "of", nrow(G))
}
sr <- do.call(rbind, rows); weight <- do.call(rbind, weight); lim <- cfg$gates

#' Skill against the baseline with an interval from resampled games
skill <- function(model, base, game, level) {
  x <- rowsum(cbind(model, base), game)
  set.seed(cfg$bootstrap$seed)
  b <- replicate(cfg$bootstrap$B, { k <- tabulate(sample.int(nrow(x), nrow(x), replace = TRUE), nrow(x)); 1 - sum(x[, 1] * k) / sum(x[, 2] * k) })
  c(1 - sum(x[, 1]) / sum(x[, 2]), stats::quantile(b, c((1 - level) / 2, (1 + level) / 2), names = FALSE))
}
an <- sr[sr$id != "other", ]
fs <- sr[sr$first_y, ]
ka <- skill((an$p - an$y)^2, (an$base - an$y)^2, an$game, lim$skill_level)
kf <- skill(-log(pmax(fs$first, 1e-4)), -log(pmax(fs$first_base, 1e-4)), fs$game, lim$skill_level)
kc <- -skill(an$p, an$y, an$game, lim$count_level)[c(1, 3, 2)]
sl <- pg_slope(an$p, an$y)
bad <- c(bad, player_yards_are_team_yards = box)
enough <- mean(weight[, 1] >= lim$min_ess_share); heavy <- mean(weight[, 2] <= lim$max_weight)
gates <- rbind(
  pg_row(1L, names(bad), bad, 0, bad == 0),
  pg_row(2L, "games_with_enough_effective_sims", enough, lim$share_of_games, enough >= lim$share_of_games),
  pg_row(2L, "games_without_a_heavy_sim", heavy, lim$share_of_games, heavy >= lim$share_of_games),
  pg_row(3L, "anytime_brier_skill", ka[1], 0, ka[2] > lim$skill_floor, ka[2], ka[3]),
  pg_row(4L, "first_touchdown_log_skill", kf[1], 0, kf[2] > lim$skill_floor, kf[2], kf[3]),
  pg_row(5L, "scorers_expected_against_actual", kc[1], lim$count_margin, kc[2] > -lim$count_margin && kc[3] < lim$count_margin, kc[2], kc[3]),
  pg_row(6L, "anytime_calibration_slope", sl, paste(lim$slope, collapse = " to "), sl >= lim$slope[1] && sl <= lim$slope[2]))
rownames(gates) <- NULL
bin <- cut(an$p, c(-1, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 1))
bins <- data.frame(chance = levels(bin), players = as.integer(table(bin)), simulated = as.numeric(tapply(an$p, bin, mean)), scored = as.numeric(tapply(an$y, bin, mean)))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
files <- c(sprintf("play_by_play_%d.rds", c(build, season)), "games.csv")
jsonlite::write_json(list(protocol_id = cfg$protocol_id, stage = stage, season = season, build = build, sims_per_game = N, git_sha = if (length(sha) == 1L) sha else NA_character_, dirty = dirty,
                          run_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), games = length(rows), players = nrow(an), passed = all(gates$pass), gates = gates, bins = bins,
                          data_md5 = as.list(tools::md5sum(stats::setNames(file.path(raw_dir, files), files)))), result_file, auto_unbox = TRUE, digits = 6, pretty = TRUE, na = "null")
gates[c("value", "low", "high")] <- lapply(gates[c("value", "low", "high")], round, 3)
print(gates, row.names = FALSE); print(bins, digits = 3)
say(if (all(gates$pass)) "PASSED every check" else paste("FAILED:", paste(gates$check[!gates$pass], collapse = ", ")))
