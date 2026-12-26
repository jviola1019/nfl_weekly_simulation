# =============================================================================
# FILE: R/play_week.R
# PURPOSE: Play out every game of a week with the play engine, for the web bundle.
#
# run_week.R calls pw_run() after the game model and hands the result to write_sim_bundle().
# It reads nflverse play-by-play and rosters through nflreadr, draws snaps from the four
# latest seasons the engine may use, and moves every matchup onto the game model's own
# average margin and total. A download or a matchup that fails is reported in source_status
# and never stops the run.
#
# Needs R/play_pool.R, R/play_engine.R, R/play_players.R and R/play_bundle.R.
# =============================================================================

PW_SEASONS <- 4L          # seasons in the pool, as in backtest/eval_windows/nfl_play_realism_v1.json
PW_SEALED <- 2025L        # its closing lines set the pool's strengths, and that holdout stays shut
PW_KICKS <- 300L          # kickoffs of the season so far that are enough to use only its rules (about four weeks)
PW_COLS <- c(PP_COLS, "kickoff_attempt", "spread_line", "total_line")

#' The seasons a week's snaps are drawn from: the latest four before it, without the sealed one
pw_seasons <- function(season, back = PW_SEASONS, sealed = PW_SEALED) {
  open <- setdiff(seq(as.integer(season) - back - length(sealed), as.integer(season) - 1L), sealed)
  utils::tail(sort(open), back)
}

#' One season's snaps, kickoffs, tries and closing lines
#' @param before Keep only weeks earlier than this one (the season being played)
pw_load <- function(season, before = Inf, load = nflreadr::load_pbp) {
  d <- as.data.frame(load(seasons = season))
  gone <- setdiff(PW_COLS, names(d))
  if (!nrow(d) || length(gone)) stop(sprintf("play-by-play for %d: %s", season, if (nrow(d)) paste("missing", paste(gone, collapse = ", ")) else "no rows"), call. = FALSE)
  d <- d[d$week < before, PW_COLS]
  if (!nrow(d)) return(NULL)
  list(plays = pp_frame(d), kicks = pp_kicks(d), tries = pp_tries(d), lines = unique(d[c("game_id", "spread_line", "total_line")]))
}

#' Kickoffs under the current rules when the season has enough of them, else the pool's newest season
pw_kicks <- function(pool, now) {
  if (NROW(now) >= PW_KICKS) return(now)
  pool[pool$season == max(pool$season), ]
}

pw_names <- function(season) {
  r <- as.data.frame(nflreadr::load_rosters(seasons = season))
  r <- r[!is.na(r$gsis_id) & !duplicated(r$gsis_id), ]
  data.frame(player_id = r$gsis_id, full_name = r$full_name, position = r$position, stringsAsFactors = FALSE)
}

#' Play out a week
#' @param games data.frame(game_id, home_team, away_team)
#' @param sims The game model's draws: game_id to list(margin =, total =)
#' @return list(matchups =, names =) for write_sim_bundle(), with status and detail for source_status
pw_run <- function(games, sims, season, week, seed, load = pw_load, names = pw_names, n = PB_SIMS, curve_n = 1500L) {
  old <- get0(".Random.seed", envir = globalenv(), inherits = FALSE)
  on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()), add = TRUE)
  set.seed(seed)
  tryCatch({
    pool <- lapply(pw_seasons(season), load)
    bind <- function(x) do.call(rbind, lapply(pool, `[[`, x))
    now <- if (week > 1L) load(as.integer(season), week)
    plays <- bind("plays"); tries <- bind("tries")
    kicks <- pw_kicks(bind("kicks"), now$kicks)
    grid <- seq(-0.4, 0.5, length.out = 7)
    # twice, as in the test: strengths need a first curve, and the final tables need the strengths
    lines <- bind("lines")
    first <- pe_points_curve(pe_tables(plays, kicks, tries, lines = lines), grid, n = curve_n)
    tab <- pe_tables(plays, kicks, tries, strength = pe_real_strengths(plays, lines, first), lines = lines)
    curve <- pe_points_curve(tab, grid, n = curve_n)
    out <- list(); bad <- character()
    for (i in seq_len(nrow(games))) {
      id <- as.character(games$game_id[i])
      usage <- if (!is.null(now)) list(away = py_usage(now$plays, games$away_team[i], week), home = py_usage(now$plays, games$home_team[i], week))
      if (is.null(usage$away) || is.null(usage$home)) usage <- NULL
      out[[id]] <- tryCatch(pb_matchup(tab, curve, c(margin = mean(sims[[id]]$margin), total = mean(sims[[id]]$total)), usage, n = n),
                            error = function(e) { bad <<- c(bad, sprintf("%s (%s)", id, conditionMessage(e))); NULL })
    }
    who <- if (is.null(now)) data.frame(player_id = character(), full_name = character(), position = character()) else names(as.integer(season))
    list(matchups = out, names = who, status = if (!length(out)) "failed" else if (length(bad)) "stale" else "ok",
         detail = paste0(sprintf("play-by-play of %s via nflreadr; %d of %d games played out", paste(pw_seasons(season), collapse = ", "), length(out), nrow(games)),
                         if (length(bad)) paste0("; not: ", paste(bad, collapse = "; ")) else ""))
  }, error = function(e) list(matchups = list(), names = NULL, status = "failed", detail = paste("no simulated plays:", conditionMessage(e))))
}
