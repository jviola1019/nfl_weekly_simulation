# =============================================================================
# FILE: R/play_pool.R
# PURPOSE: Turn nflverse play-by-play into one row per snap that says what happened
#          next: yards moved, first down, clock used, score, change of possession.
#          The play engine (R/play_engine.R) draws whole rows from it, and the realism
#          check (backtest/play/) reads real and simulated games through the same columns.
#
# Base R only. No network: the caller passes the play-by-play table.
# =============================================================================

PP_CLASSES <- c("run", "pass", "punt", "fg", "kneel", "spike", "penalty")
# What a snap leads to
PP_KINDS <- c(play_on = 0L, touchdown = 1L, field_goal = 2L, missed_fg = 3L, punt = 4L, turnover = 5L,
              downs = 6L, defense_td = 7L, safety = 8L, half_over = 9L)
PP_COLS <- c("game_id", "season", "week", "season_type", "home_team", "away_team", "play_id", "qtr", "down", "ydstogo", "yardline_100",
             "half_seconds_remaining", "posteam", "defteam", "posteam_score", "defteam_score", "play_type", "yards_gained",
             "posteam_timeouts_remaining", "defteam_timeouts_remaining", "epa", "touchdown", "td_team", "field_goal_result",
             "interception", "fumble_lost", "safety", "sack", "complete_pass", "air_yards", "qb_scramble",
             "passer_player_id", "receiver_player_id", "rusher_player_id", "td_player_id",
             "two_point_conv_result", "extra_point_result", "touchback")

# NA becomes 0 in a flag column
pp_flag <- function(x) !is.na(x) & x == 1

#' One row per snap (runs, passes, punts, field goals, kneels, spikes and penalties before the snap counts)
#' @param pbp nflverse play-by-play, any number of regular-season games
#' @return data.frame: the state before the snap, the snap, and what it led to
pp_frame <- function(pbp) {
  missing <- setdiff(PP_COLS, names(pbp))
  if (length(missing)) stop("pp_frame: play-by-play is missing ", paste(missing, collapse = ", "), call. = FALSE)
  d <- as.data.frame(pbp)[PP_COLS]
  d <- d[d$season_type == "REG" & !is.na(d$half_seconds_remaining) & !is.na(d$qtr), ]
  d <- d[order(d$game_id, d$play_id), ]
  d$half <- ifelse(d$qtr <= 2, 1L, ifelse(d$qtr <= 4, 2L, 3L))
  n <- nrow(d)
  # The clock: from this row to the next row of any kind in the same half
  same_half <- c(d$game_id[-1] == d$game_id[-n] & d$half[-1] == d$half[-n], FALSE)
  d$el <- ifelse(same_half, d$half_seconds_remaining - c(d$half_seconds_remaining[-1], 0), d$half_seconds_remaining)
  d$el <- pmin(pmax(d$el, 0), 75)
  cls <- c(run = "run", pass = "pass", punt = "punt", field_goal = "fg", qb_kneel = "kneel", qb_spike = "spike", no_play = "penalty")
  d$cls <- unname(cls[d$play_type])
  s <- d[!is.na(d$cls) & !is.na(d$down) & !is.na(d$posteam) & d$posteam != "" & !is.na(d$yardline_100), ]
  m <- nrow(s)
  nx <- c(seq_len(m)[-1], NA)
  same <- !is.na(nx) & s$game_id[nx] == s$game_id & s$half[nx] == s$half
  same[is.na(same)] <- FALSE
  keeps <- same & s$posteam[nx] == s$posteam
  keeps[is.na(keeps)] <- FALSE
  td <- pp_flag(s$touchdown) & !is.na(s$td_team) & s$cls != "penalty"
  own <- td & s$td_team == s$posteam
  other <- td & s$td_team != s$posteam
  made <- s$cls == "fg" & !is.na(s$field_goal_result) & s$field_goal_result == "made"
  lost <- pp_flag(s$interception) | pp_flag(s$fumble_lost)
  k <- rep(PP_KINDS[["play_on"]], m)
  k[!same] <- PP_KINDS[["half_over"]]
  swap <- same & !keeps
  k[swap] <- ifelse(s$cls[swap] == "punt", PP_KINDS[["punt"]],
                    ifelse(s$cls[swap] == "fg", PP_KINDS[["missed_fg"]],
                           ifelse(lost[swap], PP_KINDS[["turnover"]], PP_KINDS[["downs"]])))
  # A half that ends on a turnover or a miss still ended that way
  k[!same & lost & s$cls %in% c("run", "pass")] <- PP_KINDS[["turnover"]]
  k[!same & s$cls == "fg"] <- PP_KINDS[["missed_fg"]]
  k[made] <- PP_KINDS[["field_goal"]]
  k[pp_flag(s$safety)] <- PP_KINDS[["safety"]]
  k[other] <- PP_KINDS[["defense_td"]]
  k[own] <- PP_KINDS[["touchdown"]]
  on <- k == PP_KINDS[["play_on"]]
  next_yl <- s$yardline_100[nx]
  next_dn <- s$down[nx]
  data.frame(
    game_id = s$game_id, season = s$season, week = s$week, home = s$home_team, away = s$away_team, off = s$posteam, def = s$defteam,
    half = s$half, qtr = as.integer(s$qtr), clock = s$half_seconds_remaining, dn = as.integer(s$down), dist = as.integer(s$ydstogo), yl = as.integer(s$yardline_100),
    lead = as.integer(s$posteam_score - s$defteam_score), to_off = as.integer(s$posteam_timeouts_remaining), to_def = as.integer(s$defteam_timeouts_remaining),
    cls = s$cls, yards = ifelse(is.na(s$yards_gained) | s$cls == "penalty", 0L, as.integer(s$yards_gained)), epa = ifelse(is.na(s$epa), 0, s$epa),
    sack = pp_flag(s$sack), complete = pp_flag(s$complete_pass), scramble = pp_flag(s$qb_scramble), int = pp_flag(s$interception), air = s$air_yards,
    passer = s$passer_player_id, target = s$receiver_player_id, rusher = s$rusher_player_id, scorer = ifelse(own, s$td_player_id, NA),
    el = s$el, kind = as.integer(k), adv = ifelse(on, s$yardline_100 - next_yl, 0L),
    first = on & next_dn == 1L & !(s$cls == "penalty" & s$down == 1L & s$ydstogo - (s$yardline_100 - next_yl) == s$ydstogo[nx]),
    again = on & s$cls == "penalty" & next_dn == s$down,
    next_yl = ifelse(k %in% c(3L, 4L, 5L, 6L) & same, next_yl, NA), touchback = pp_flag(s$touchback),
    # A few rows are out of order in the source (the clock runs backwards, or the ball jumps)
    usable = !(same & s$half_seconds_remaining[nx] > s$half_seconds_remaining) & !(on & abs(s$yardline_100 - next_yl - ifelse(is.na(s$yards_gained), 0, s$yards_gained)) > 30),
    used_off = ifelse(keeps, pmax(0L, s$posteam_timeouts_remaining - s$posteam_timeouts_remaining[nx]), 0L),
    used_def = ifelse(keeps, pmax(0L, s$defteam_timeouts_remaining - s$defteam_timeouts_remaining[nx]), 0L),
    stringsAsFactors = FALSE, row.names = NULL)
}

#' Kickoffs: where the next drive starts, the clock it used, and who has the ball
pp_kicks <- function(pbp) {
  d <- as.data.frame(pbp)[c(PP_COLS, "kickoff_attempt")]
  d <- d[d$season_type == "REG" & !is.na(d$half_seconds_remaining) & !is.na(d$qtr), ]
  d <- d[order(d$game_id, d$play_id), ]
  d$half <- ifelse(d$qtr <= 2, 1L, ifelse(d$qtr <= 4, 2L, 3L))
  n <- nrow(d)
  same <- c(d$game_id[-1] == d$game_id[-n] & d$half[-1] == d$half[-n], FALSE)
  el <- ifelse(same, d$half_seconds_remaining - c(d$half_seconds_remaining[-1], 0), d$half_seconds_remaining)
  snap <- which(!is.na(d$down) & !is.na(d$yardline_100) & !is.na(d$posteam) & d$posteam != "")
  k <- which(pp_flag(d$kickoff_attempt) & d$play_type %in% "kickoff")
  nxt <- snap[findInterval(k, snap) + 1L]
  ok <- !is.na(nxt) & d$game_id[nxt] == d$game_id[k] & d$half[nxt] == d$half[k]
  td <- pp_flag(d$touchdown[k])
  use <- ok & !td
  # posteam is the receiving team on an nflverse kickoff row
  data.frame(season = d$season[k], half = d$half[k], clock = d$half_seconds_remaining[k], lead = as.integer(d$defteam_score[k] - d$posteam_score[k]),
             el = pmin(pmax(el[k], 0), 20), start = ifelse(use, d$yardline_100[nxt], NA), kept = use & d$posteam[nxt] != d$posteam[k],
             td = td & !is.na(d$td_team[k]) & d$td_team[k] == d$posteam[k], ok = ok | td, stringsAsFactors = FALSE)
}

#' Tries after a touchdown: how often teams go for two, by the lead after the touchdown, and how often each works
pp_tries <- function(pbp) {
  d <- as.data.frame(pbp)
  d <- d[d$season_type == "REG" & (!is.na(d$extra_point_result) | !is.na(d$two_point_conv_result)), ]
  two <- !is.na(d$two_point_conv_result)
  data.frame(season = d$season, late = d$qtr >= 4, lead = as.integer(d$posteam_score - d$defteam_score), two = two,
             good = ifelse(two, d$two_point_conv_result %in% "success", d$extra_point_result %in% "good"), stringsAsFactors = FALSE)
}
