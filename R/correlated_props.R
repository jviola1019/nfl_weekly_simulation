# =============================================================================
# FILE: R/correlated_props.R
# PURPOSE: Generate player props correlated with game simulation
#
# VERSION: 2.9.0
# LAST UPDATED: 2026-02-03
#
# DESCRIPTION:
#   Core module for running player props that are statistically correlated
#   with game simulation outcomes. Uses Gaussian copula to link player
#   statistics to game totals, ensuring props reflect same-game context.
#
# CORRELATION MODEL:
#   - Player props linked to game simulation via Gaussian copula
#   - Same random seed ensures consistency across simulation
#   - Correlations derived from 2019-2024 NFL data (nflreadr)
#
# KEY CORRELATIONS (empirically validated):
#   - QB passing yards ↔ game total: r = 0.75
#   - RB rushing yards ↔ game total: r = 0.60
#   - WR receiving yards ↔ team passing: r = 0.50
#   - TD probability ↔ game total: r = 0.40
#   - Same-team WRs: r = -0.15 (cannibalization)
# =============================================================================

# Source props config if available
local({
  config_path <- file.path(getwd(), "sports", "nfl", "props", "props_config.R")
  if (file.exists(config_path)) source(config_path, local = FALSE)
})

# Source the team and player key helpers (the quote cache is joined by id, audit P9)
local({
  keys_path <- file.path(getwd(), "R", "prop_keys.R")
  if (file.exists(keys_path)) source(keys_path, local = FALSE)
})

# Source the pricing arithmetic (devig, Kalshi fee, best-EV quote; audit P12)
local({
  pricing_path <- file.path(getwd(), "R", "prop_pricing.R")
  if (file.exists(pricing_path)) source(pricing_path, local = FALSE)
})

# Source prop odds API if available
local({
  api_path <- file.path(getwd(), "R", "prop_odds_api.R")
  if (file.exists(api_path)) source(api_path, local = FALSE)
})

# =============================================================================
# CORRELATION COEFFICIENTS
# =============================================================================

#' Get correlation coefficient for prop type with game total
#'
#' Returns empirically-derived correlation between player stat and game total.
#' Based on 2019-2024 NFL data analysis.
#'
#' @param position Player position (QB, RB, WR, TE)
#' @param prop_type Prop type (passing, rushing, receiving, td)
#' @return Correlation coefficient (r)
#' @export
get_game_correlation <- function(position, prop_type) {
  # Use config values if available, otherwise use defaults
  corr <- switch(prop_type,
    passing = if (exists("PROP_GAME_CORR_PASSING")) PROP_GAME_CORR_PASSING else 0.75,
    rushing = if (exists("PROP_GAME_CORR_RUSHING")) PROP_GAME_CORR_RUSHING else 0.60,
    receiving = if (exists("PROP_GAME_CORR_RECEIVING")) PROP_GAME_CORR_RECEIVING else 0.50,
    td = if (exists("PROP_GAME_CORR_TD")) PROP_GAME_CORR_TD else 0.40,
    0.50  # Default
  )

  # Position-specific adjustments
  if (position == "QB" && prop_type == "passing") {
    corr <- corr  # QB passing is the primary driver

  } else if (position == "RB" && prop_type == "rushing") {
    # RB rushing inversely correlated with game total in blowouts
    corr <- corr * 0.9
  }

  corr
}

#' Get intra-team correlation for same position players
#'
#' Returns correlation between players of same position on same team.
#' Negative correlation reflects target/touch cannibalization.
#'
#' @param position Player position
#' @return Correlation coefficient (typically negative)
#' @export
get_intrateam_correlation <- function(position) {
  if (exists("PROP_SAME_TEAM_CORR")) {
    return(PROP_SAME_TEAM_CORR)
  }

  # Default cannibalization effects
  switch(position,
    WR = -0.15,   # WR1 and WR2 compete for targets
    RB = -0.20,   # RB1 and RB2 compete for touches
    TE = -0.10,   # Less competition
    0.00          # Default (no correlation)
  )
}

# =============================================================================
# GAUSSIAN COPULA FUNCTIONS
# =============================================================================

#' Generate correlated random variates using Gaussian copula
#'
#' Uses Cholesky decomposition to generate correlated standard normal variates
#' based on a reference Z-score vector and target correlation.
#'
#' @param n Number of variates to generate
#' @param rho Target correlation coefficient
#' @param z_reference Reference Z-scores (from game simulation)
#' @param seed Random seed for reproducibility
#' @return Vector of correlated Z-scores
#' @export
generate_correlated_variates <- function(n, rho, z_reference = NULL, seed = NULL) {
  if (!is.null(seed)) set.seed(seed)

  if (is.null(z_reference)) {
    # No reference, generate independent
    return(rnorm(n))
  }

  # Ensure same length
  if (length(z_reference) != n) {
    z_reference <- z_reference[seq_len(n)]
  }

  # Cholesky decomposition approach:
  # Z_corr = rho * Z_ref + sqrt(1 - rho^2) * Z_independent
  z_independent <- rnorm(n)
  z_correlated <- rho * z_reference + sqrt(pmax(1 - rho^2, 0)) * z_independent

  z_correlated
}

#' Transform game totals to Z-scores
#'
#' Standardizes game simulation totals for use in copula correlation.
#'
#' @param game_totals Vector of simulated game totals
#' @return Vector of Z-scores
#' @export
totals_to_zscores <- function(game_totals) {
  mu <- mean(game_totals, na.rm = TRUE)
  sigma <- sd(game_totals, na.rm = TRUE)

  if (is.na(sigma) || sigma <= 0) {
    sigma <- 10  # Fallback
  }

  (game_totals - mu) / sigma
}

# =============================================================================
# PLAYER DATA LOADING
# =============================================================================

#' Load player projections for a game
#'
#' @param home_team Home team abbreviation
#' @param away_team Away team abbreviation
#' @param season Season year
#' @param week Week number (optional)
#' @return Tibble with player projections
#' @keywords internal
load_game_players <- function(home_team, away_team, season, week = NULL) {
  # Source data_sources.R to get fallback function
  data_sources_path <- file.path(getwd(), "sports", "nfl", "props", "data_sources.R")
  if (file.exists(data_sources_path)) {
    source(data_sources_path, local = TRUE)
  }

  # Use fallback-enabled projection loading (handles future games)
  if (exists("get_player_projections_with_fallback", mode = "function")) {
    projections <- tryCatch(
      get_player_projections_with_fallback(
        season = season,
        week = if (!is.null(week)) week else 18,
        home_team = home_team,
        away_team = away_team,
        min_games = 3
      ),
      error = function(e) {
        warning(sprintf("Fallback projection loading failed: %s", e$message))
        NULL
      }
    )

    if (!is.null(projections) && nrow(projections) > 0) {
      message(sprintf("  Loaded %d players for %s @ %s%s",
                      nrow(projections), away_team, home_team,
                      if (any(projections$is_projection)) " (using fallback)" else ""))
      return(projections)
    }
  }

  # Legacy fallback: Try basic load_player_projections
  if (exists("load_player_projections", mode = "function")) {
    projections <- tryCatch(
      load_player_projections(season),
      error = function(e) NULL
    )
    if (!is.null(projections) && nrow(projections) > 0) {
      return(projections %>%
        dplyr::filter(recent_team %in% c(home_team, away_team)) %>%
        dplyr::mutate(is_projection = FALSE, is_baseline = FALSE))
    }
  }

  # Return empty tibble if all loading fails
  warning(sprintf("No player data available for %s @ %s", away_team, home_team))
  tibble::tibble(
    player_id = character(),
    player_name = character(),
    position = character(),
    recent_team = character(),
    avg_passing_yards = numeric(),
    avg_rushing_yards = numeric(),
    avg_receiving_yards = numeric(),
    avg_touchdowns = numeric(),
    is_projection = logical(),
    is_baseline = logical()
  )
}

# =============================================================================
# DEFENSE AND GAME CONTEXT ADJUSTMENTS
# =============================================================================

#' Defense multipliers from a play-by-play table (pure: no network)
#'
#' League average = 1.0. A defense that allows more yards than average gives the
#' offence facing it a multiplier above 1. The multipliers are built elementwise,
#' one per team (audit P13: the old `if_else(avg > 0, <32 values>, 1)` could not
#' recycle and always errored).
#'
#' @param pbp Play-by-play with defteam, play_type, week, passing_yards, rushing_yards
#' @param weeks Optional weeks to include (the caller passes only weeks played before the game)
#' @return Tibble team, pass_def_multiplier, rush_def_multiplier, recv_def_multiplier; NULL if no rows
#' @keywords internal
compute_defense_multipliers <- function(pbp, weeks = NULL) {
  if (is.null(pbp) || nrow(pbp) == 0) return(NULL)
  if (!"game_id" %in% names(pbp)) {
    stop("compute_defense_multipliers: pbp has no game_id, so yards cannot be taken per game", call. = FALSE)
  }
  if (!is.null(weeks)) pbp <- pbp[pbp$week %in% weeks, , drop = FALSE]
  if (nrow(pbp) == 0) return(NULL)

  # Per game, not season totals: mid-season, a team past its bye has played one game fewer,
  # and a total would make it look like a better defense (final review I5)
  defense_stats <- pbp %>%
    dplyr::filter(!is.na(defteam), !is.na(play_type)) %>%
    dplyr::group_by(defteam) %>%
    dplyr::summarize(
      games = dplyr::n_distinct(game_id),
      pass_yards_allowed = sum(passing_yards, na.rm = TRUE) / games,
      rush_yards_allowed = sum(rushing_yards, na.rm = TRUE) / games,
      .groups = "drop"
    )
  if (nrow(defense_stats) == 0) return(NULL)

  scale_to_multiplier <- function(allowed, lo, hi) {
    avg <- mean(allowed, na.rm = TRUE)
    if (!is.finite(avg) || avg <= 0) return(rep(1, length(allowed)))
    pmin(pmax(allowed / avg, lo), hi)
  }
  pass_mult <- scale_to_multiplier(defense_stats$pass_yards_allowed, 0.80, 1.20)

  tibble::tibble(
    team = defense_stats$defteam,
    # Higher yards allowed = easier defense = higher multiplier for the opponent
    pass_def_multiplier = pass_mult,
    rush_def_multiplier = scale_to_multiplier(defense_stats$rush_yards_allowed, 0.75, 1.25),
    recv_def_multiplier = pass_mult   # same as pass for receiving
  )
}

#' Load defense rankings for a season (the only definition: audit P13)
#'
#' @param season Season year
#' @param weeks Optional weeks to include (default all: a historical run should pass the
#'   weeks played before its game so later games do not leak in)
#' @param pbp Optional play-by-play table (a test seam; default loads the season)
#' @return Tibble with team defense multipliers; NULL (and a message) when no data
#' @keywords internal
load_defense_rankings <- function(season, weeks = NULL, pbp = NULL) {
  if (is.null(pbp)) {
    pbp <- tryCatch(nflreadr::load_pbp(seasons = season), error = function(e) {
      message(sprintf("  Defense rankings unavailable: %s", e$message))
      NULL
    })
  }
  ranks <- compute_defense_multipliers(pbp, weeks)
  if (is.null(ranks)) message("  Defense rankings unavailable: no play-by-play rows")
  ranks
}

#' Apply defense adjustments to player projections
#'
#' Multiplies baseline projections by opponent defense efficiency.
#' A higher multiplier means the defense allows more yards.
#'
#' @param players Tibble of player projections
#' @param home_team Home team abbreviation
#' @param away_team Away team abbreviation
#' @param season Season year
#' @return Adjusted player projections
#' @keywords internal
apply_defense_adjustments <- function(players, home_team, away_team, season,
                                      weeks = NULL, defense_ranks = NULL) {
  if (is.null(defense_ranks)) {
    defense_ranks <- tryCatch({
      load_defense_rankings(season, weeks)
    }, error = function(e) {
      message(sprintf("  Defense rankings failed: %s", e$message))
      NULL
    })
  }

  if (is.null(defense_ranks) || nrow(defense_ranks) == 0) {
    message("  Defense adjustments NEUTRAL: no rankings, every multiplier is 1.0")
    defense_ranks <- tibble::tibble(
      team = unique(c(home_team, away_team)),
      pass_def_multiplier = 1.0,
      rush_def_multiplier = 1.0,
      recv_def_multiplier = 1.0
    )
  }

  # Home team faces away defense, away team faces home defense
  players %>%
    dplyr::mutate(
      opponent = dplyr::if_else(recent_team == home_team, away_team, home_team),
      pass_def_mult = defense_ranks$pass_def_multiplier[match(opponent, defense_ranks$team)],
      rush_def_mult = defense_ranks$rush_def_multiplier[match(opponent, defense_ranks$team)],
      recv_def_mult = defense_ranks$recv_def_multiplier[match(opponent, defense_ranks$team)],
      # Apply multipliers (default to 1.0 if missing)
      pass_def_mult = dplyr::coalesce(pass_def_mult, 1.0),
      rush_def_mult = dplyr::coalesce(rush_def_mult, 1.0),
      recv_def_mult = dplyr::coalesce(recv_def_mult, 1.0),
      # Adjust projections
      avg_passing_yards = dplyr::if_else(
        !is.na(avg_passing_yards),
        avg_passing_yards * pass_def_mult,
        avg_passing_yards
      ),
      avg_rushing_yards = dplyr::if_else(
        !is.na(avg_rushing_yards),
        avg_rushing_yards * rush_def_mult,
        avg_rushing_yards
      ),
      avg_receiving_yards = dplyr::if_else(
        !is.na(avg_receiving_yards),
        avg_receiving_yards * recv_def_mult,
        avg_receiving_yards
      )
    ) %>%
    dplyr::select(-opponent, -pass_def_mult, -rush_def_mult, -recv_def_mult)
}

#' Apply game context adjustments (dome, weather, home field)
#'
#' @param players Tibble of player projections
#' @param game Game data with home_team and optional roof column
#' @return Adjusted player projections
#' @keywords internal
apply_game_context <- function(players, game) {
  is_dome <- if (!is.null(game$roof)) {
    tolower(game$roof) %in% c("dome", "closed", "retractable")
  } else {
    FALSE
  }

  home_team <- if (!is.null(game$home_team)) game$home_team else NA_character_

  # Get adjustment constants from config or use defaults
  pass_home_adj <- if (exists("PASSING_YARDS_HOME_ADJ")) PASSING_YARDS_HOME_ADJ else 5
  rush_home_adj <- if (exists("RUSHING_YARDS_HOME_ADJ")) RUSHING_YARDS_HOME_ADJ else 3
  recv_home_adj <- if (exists("RECEIVING_YARDS_HOME_ADJ")) RECEIVING_YARDS_HOME_ADJ else 4
  pass_dome_adj <- if (exists("PASSING_YARDS_DOME_ADJ")) PASSING_YARDS_DOME_ADJ else 12
  recv_dome_adj <- if (exists("RECEIVING_YARDS_DOME_ADJ")) RECEIVING_YARDS_DOME_ADJ else 8

  players %>%
    dplyr::mutate(
      is_home = !is.na(home_team) & recent_team == home_team,
      # Home field advantage
      avg_passing_yards = dplyr::if_else(
        !is.na(avg_passing_yards) & is_home,
        avg_passing_yards + pass_home_adj,
        avg_passing_yards
      ),
      avg_rushing_yards = dplyr::if_else(
        !is.na(avg_rushing_yards) & is_home,
        avg_rushing_yards + rush_home_adj,
        avg_rushing_yards
      ),
      avg_receiving_yards = dplyr::if_else(
        !is.na(avg_receiving_yards) & is_home,
        avg_receiving_yards + recv_home_adj,
        avg_receiving_yards
      ),
      # Dome bonus (for indoor games)
      avg_passing_yards = dplyr::if_else(
        !is.na(avg_passing_yards) & is_dome,
        avg_passing_yards + pass_dome_adj,
        avg_passing_yards
      ),
      avg_receiving_yards = dplyr::if_else(
        !is.na(avg_receiving_yards) & is_dome,
        avg_receiving_yards + recv_dome_adj,
        avg_receiving_yards
      )
    ) %>%
    dplyr::select(-is_home)
}

# =============================================================================
# CORRELATED PROP SIMULATION
# =============================================================================

#' Simulate single player prop with game correlation
#'
#' @param baseline Player's baseline projection
#' @param sd Standard deviation
#' @param z_game Z-scores from game simulation
#' @param rho Correlation with game total
#' @param n_trials Number of trials
#' @param distribution Distribution type ("normal" or "negbin")
#' @return Vector of simulated values
#' @keywords internal
simulate_correlated_prop <- function(baseline, sd, z_game, rho,
                                     n_trials, distribution = "normal") {
  # Generate correlated Z-scores
  z_correlated <- generate_correlated_variates(n_trials, rho, z_game)

  if (distribution == "normal") {
    # Transform to normal with player's parameters
    values <- baseline + sd * z_correlated
    values <- pmax(0, values)  # No negative yards
  } else if (distribution == "negbin") {
    # For touchdowns - transform via uniform to negative binomial
    u_correlated <- pnorm(z_correlated)

    # Calculate NB parameters
    overdispersion <- if (exists("TD_OVERDISPERSION")) TD_OVERDISPERSION else 1.5
    size <- baseline / (overdispersion - 1)
    size <- pmax(size, 0.1)  # Ensure positive

    values <- qnbinom(u_correlated, size = size, mu = baseline)
  } else if (distribution %in% c("poisson", "count")) {
    # For receptions/completions - Poisson via copula
    u_correlated <- pnorm(z_correlated)
    lambda <- pmax(baseline, 0.1)
    values <- qpois(u_correlated, lambda = lambda)
  } else {
    values <- baseline + sd * z_correlated
    values <- pmax(0, values)
  }

  values
}

#' Run player props for single game with correlation
#'
#' @param game_sim Game simulation results with home/away scores
#' @param home_team Home team abbreviation
#' @param away_team Away team abbreviation
#' @param season Season year
#' @param prop_types Vector of prop types to simulate
#' @return Tibble with player prop projections
#' @export
run_game_props <- function(game_sim, home_team, away_team, season,
                           prop_types = c("passing", "rushing", "receiving", "receptions", "td"),
                           prop_odds_cache = NULL,
                           game_id = NULL, kickoff = NULL, week = NULL,
                           players = NULL, defense_ranks = NULL, now = Sys.time(),
                           box_trials = 0L) {

  # Extract game totals from simulation
  if (is.list(game_sim) && "total" %in% names(game_sim)) {
    game_totals <- game_sim$total
  } else if (is.list(game_sim) && all(c("home", "away") %in% names(game_sim))) {
    game_totals <- game_sim$home + game_sim$away
  } else {
    # No game simulation available, use independent simulation
    game_totals <- NULL
  }

  n_trials <- if (!is.null(game_totals)) length(game_totals) else 50000

  # Convert game totals to Z-scores for copula
  z_game <- if (!is.null(game_totals)) totals_to_zscores(game_totals) else NULL

  # Load prop odds from source if not provided and enabled
  if (is.null(prop_odds_cache) && exists("USE_REAL_PROP_ODDS") && USE_REAL_PROP_ODDS) {
    prop_odds_cache <- tryCatch({
      if (exists("resolve_prop_odds_cache", mode = "function")) {
        resolve_prop_odds_cache()
      } else {
        NULL
      }
    }, error = function(e) {
      message(sprintf("  Prop odds source unavailable: %s", e$message))
      NULL
    })
  }

  # Load player data (`players` is a test seam)
  if (is.null(players)) players <- load_game_players(home_team, away_team, season)

  if (nrow(players) == 0) {
    message(sprintf("  No player data for %s @ %s", away_team, home_team))
    return(tibble::tibble())
  }

  # Apply defense adjustments based on opponent strength (skip if fails)
  players <- tryCatch({
    # only games played before this one count (week 1: none, so the adjustment is neutral and says so)
    adjusted <- apply_defense_adjustments(
      players, home_team, away_team, season,
      weeks = if (!is.null(week)) seq_len(week - 1L) else NULL,
      defense_ranks = defense_ranks
    )
    if (!is.null(adjusted) && nrow(adjusted) > 0) adjusted else players
  }, error = function(e) {
    message(sprintf("  Defense adjustments skipped: %s", e$message))
    players
  })

  # Apply game context adjustments (home field, dome)
  game_context <- list(home_team = home_team, away_team = away_team, roof = NULL)
  players <- tryCatch({
    adjusted <- apply_game_context(players, game_context)
    if (!is.null(adjusted) && nrow(adjusted) > 0) adjusted else players
  }, error = function(e) {
    message(sprintf("  Context adjustments skipped: %s", e$message))
    players
  })

  # Ensure required columns exist with defaults
  if (!"avg_passing_yards" %in% names(players)) players$avg_passing_yards <- NA_real_
  if (!"avg_rushing_yards" %in% names(players)) players$avg_rushing_yards <- NA_real_
  if (!"avg_receiving_yards" %in% names(players)) players$avg_receiving_yards <- NA_real_
  if (!"avg_receptions" %in% names(players)) players$avg_receptions <- NA_real_
  if (!"sd_receptions" %in% names(players)) players$sd_receptions <- NA_real_

  line_quantile <- if (exists("PROP_FALLBACK_LINE_QUANTILE")) PROP_FALLBACK_LINE_QUANTILE else 0.50
  market_vig <- if (exists("PROP_MARKET_VIG")) PROP_MARKET_VIG else 0.045
  book_priority <- if (exists("PROP_ODDS_BOOK_PRIORITY")) PROP_ODDS_BOOK_PRIORITY else c("draftkings", "fanduel")
  allow_model_lines <- isTRUE(if (exists("PROP_ALLOW_MODEL_LINES")) PROP_ALLOW_MODEL_LINES else TRUE)
  allow_model_odds <- isTRUE(if (exists("PROP_ALLOW_MODEL_ODDS")) PROP_ALLOW_MODEL_ODDS else FALSE)
  debug_props <- isTRUE(getOption("nfl.props.debug", FALSE))

  as_scalar_num <- function(x) {
    if (is.null(x)) return(NA_real_)
    if (is.list(x)) x <- unlist(x, recursive = TRUE, use.names = FALSE)
    x <- suppressWarnings(as.numeric(x))
    if (!length(x)) return(NA_real_)
    x[1]
  }

  resolve_sd <- function(row, sd_col, fallback) {
    if (!is.null(row) && sd_col %in% names(row)) {
      sd_val <- suppressWarnings(as.numeric(row[[sd_col]][1]))
      if (is.finite(sd_val) && sd_val > 0) return(sd_val)
    }
    fallback
  }

  # Why a prop has no market price, by "player|market" (audit P14, rule M11)
  unpriced_log <- list()
  quote_log <- list()   # what the price came from, by "player|market"
  draw_log <- list()    # whole simulated games, when box_trials > 0 (R/box_scores.R)
  keep_draws <- function(player_name, team, position, market_id, sim_values, line) {
    if (box_trials <= 0) return(invisible(NULL))
    ids <- unique(players$player_id[players$player_name == player_name])
    if (length(ids) != 1 || is.na(ids)) return(invisible(NULL))   # no id, no box score: names are never matched
    quoted <- if (is.null(prop_odds_cache) || !all(c("player_id", "prop_type", "game_id") %in% names(prop_odds_cache))) numeric() else {
      q <- prop_odds_cache[prop_odds_cache$player_id %in% ids & prop_odds_cache$prop_type %in% market_id &
                             prop_odds_cache$game_id %in% game_id, , drop = FALSE]
      unlist(lapply(intersect(c("line", "line_over", "line_under"), names(q)), function(k) suppressWarnings(as.numeric(q[[k]]))))
    }
    draw_log[[length(draw_log) + 1]] <<- bs_draw_entry(as.character(ids), player_name, position, team, market_id, sim_values,
                                                       box_trials, line, quoted)
  }

  # `sim_values` or `p_yes` given: the best-EV quote across books and Kalshi, fee included (P12).
  # Neither: the display lookups for one named book.
  get_market_line_for_books <- function(player_name, prop_type, books = NULL,
                                        sim_values = NULL, p_yes = NULL) {
    key <- paste(player_name, prop_type, sep = "|")
    note <- function(reason) unpriced_log[[key]] <<- reason
    if (is.null(prop_odds_cache)) {
      note("No prop lines loaded")
      return(NULL)
    }
    ids <- unique(players$player_id[players$player_name == player_name])
    if (length(ids) != 1) {
      note("Player id unresolved")
      return(NULL)
    }
    found <- get_market_prop_line(
      ids,
      prop_type,
      prop_odds_cache,
      game_id = game_id,
      kickoff = kickoff,
      now = now,
      preferred_books = books,
      on_unpriced = note,
      sim_values = sim_values,
      p_yes = p_yes
    )
    if (!is.null(found) && (!is.null(sim_values) || !is.null(p_yes))) {
      quote_log[[key]] <<- list(venue = found$venue, fair_over = found$fair_over,
                                captured_at = found$captured_at)
    }
    found
  }

  resolve_two_way_market <- function(sim_values, market_line) {
    line <- if (!is.null(market_line)) as_scalar_num(market_line$line) else NA_real_
    line_over <- if (!is.null(market_line) && "line_over" %in% names(market_line)) {
      as_scalar_num(market_line$line_over)
    } else NA_real_
    line_under <- if (!is.null(market_line) && "line_under" %in% names(market_line)) {
      as_scalar_num(market_line$line_under)
    } else NA_real_

    line_source <- if (!is.null(market_line) &&
                       (is.finite(line_over) || is.finite(line_under) || is.finite(line))) {
      "market"
    } else if (allow_model_lines) {
      "model"
    } else {
      "missing"
    }

    if (!is.finite(line) && allow_model_lines &&
        exists("derive_prop_market_from_sim", mode = "function")) {
      derived <- derive_prop_market_from_sim(sim_values, line_quantile = line_quantile, vig = market_vig)
      line <- derived$line
    }

    if (!is.finite(line_over)) line_over <- line
    if (!is.finite(line_under)) line_under <- line

    p_over <- if (is.finite(line_over)) mean(sim_values > line_over) else NA_real_
    p_under <- if (is.finite(line_under)) mean(sim_values < line_under) else NA_real_
    p_push_over <- if (is.finite(line_over)) mean(sim_values == line_over) else NA_real_
    p_push_under <- if (is.finite(line_under)) mean(sim_values == line_under) else NA_real_
    p_push <- if (is.finite(line_over) && is.finite(line_under) &&
                  abs(line_over - line_under) <= 0.001) {
      p_push_over
    } else {
      NA_real_
    }

    over_odds <- if (!is.null(market_line)) as_scalar_num(market_line$over_odds) else NA_real_
    under_odds <- if (!is.null(market_line)) as_scalar_num(market_line$under_odds) else NA_real_
    odds_source <- if (is.finite(over_odds) && is.finite(under_odds)) {
      "market"
    } else if (allow_model_odds) {
      "model"
    } else {
      "missing"
    }

    if (allow_model_odds && (!is.finite(over_odds) || !is.finite(under_odds))) {
      if (exists("derive_two_way_odds_from_probs", mode = "function")) {
        derived_odds <- derive_two_way_odds_from_probs(p_over, p_under, vig = market_vig)
        if (!is.finite(over_odds)) over_odds <- derived_odds$over_odds
        if (!is.finite(under_odds)) under_odds <- derived_odds$under_odds
      }
    }

    if (!is.finite(over_odds) || !is.finite(under_odds)) {
      odds_source <- "missing"
    }

    list(
      line = line,
      line_over = line_over,
      line_under = line_under,
      line_source = line_source,
      over_odds = over_odds,
      under_odds = under_odds,
      odds_source = odds_source,
      p_over = p_over,
      p_under = p_under,
      p_push = p_push,
      p_push_over = p_push_over,
      p_push_under = p_push_under
    )
  }

  log_prop_error <- function(label, idx, err) {
    message(sprintf("    Skipping %s %d: %s", label, idx, err$message))
    if (debug_props) {
      err_call <- conditionCall(err)
      if (!is.null(err_call)) {
        message(paste("Error call:", paste(deparse(err_call), collapse = " ")))
      }
      calls <- sys.calls()
      if (length(calls)) {
        call_lines <- vapply(calls, function(x) paste(deparse(x), collapse = " "), character(1))
        message(paste(call_lines, collapse = "\n"))
      } else {
        message("No traceback available")
      }
    }
  }

  results_list <- list()

  # Process each prop type
  for (prop_type in prop_types) {

    if (prop_type == "passing") {
      qbs <- tryCatch({
        players %>% dplyr::filter(position == "QB", !is.na(avg_passing_yards))
      }, error = function(e) tibble::tibble())

      if (nrow(qbs) > 0) {
        for (i in seq_len(nrow(qbs))) {
          tryCatch({
            qb <- qbs[i, ]
            qb_name <- as.character(qb$player_name[1])
            qb_team <- as.character(qb$recent_team[1])
            qb_passing <- as.numeric(qb$avg_passing_yards[1])

            rho <- get_game_correlation("QB", "passing")
            # Scale SD proportionally to baseline (CV ~0.29 from NFL data)
            baseline_sd <- resolve_sd(qb, "sd_passing_yards", max(qb_passing * 0.29, 15))

            sim_values <- simulate_correlated_prop(
              baseline = qb_passing,
              sd = baseline_sd,
              z_game = z_game,
              rho = rho,
              n_trials = n_trials,
              distribution = "normal"
            )

            # Model projection is the simulation median
            projection <- round(median(sim_values), 1)

            # Get market line from API when available; otherwise derive from simulation
            market_line <- get_market_line_for_books(qb_name, "passing_yards", sim_values = sim_values)
            market_line_dk <- get_market_line_for_books(qb_name, "passing_yards", books = "draftkings")
            market_line_fd <- get_market_line_for_books(qb_name, "passing_yards", books = "fanduel")

            resolved <- resolve_two_way_market(sim_values, market_line)
            line <- resolved$line
            line_over <- resolved$line_over
            line_under <- resolved$line_under
            line_source <- resolved$line_source
            over_odds <- resolved$over_odds
            under_odds <- resolved$under_odds
            odds_source <- resolved$odds_source
            p_over <- resolved$p_over
            p_under <- resolved$p_under
            p_push <- resolved$p_push
            p_push_over <- resolved$p_push_over
            p_push_under <- resolved$p_push_under
            keep_draws(qb_name, qb_team, "QB", "passing_yards", sim_values, line)

            # Calculate EV using actual market odds (skip when odds missing)
            dec_over <- ifelse(
              is.finite(over_odds),
              ifelse(over_odds >= 0, 1 + over_odds/100, 1 + 100/abs(over_odds)),
              NA_real_
            )
            dec_under <- ifelse(
              is.finite(under_odds),
              ifelse(under_odds >= 0, 1 + under_odds/100, 1 + 100/abs(under_odds)),
              NA_real_
            )
            ev_over <- ifelse(
              is.finite(dec_over),
              p_over * (dec_over - 1) - (1 - p_over - p_push_over),
              NA_real_
            )
            ev_under <- ifelse(
              is.finite(dec_under),
              p_under * (dec_under - 1) - (1 - p_under - p_push_under),
              NA_real_
            )

            odds_present <- isTRUE(
              length(over_odds) > 0 && length(under_odds) > 0 &&
                is.finite(over_odds[1]) && is.finite(under_odds[1])
            )
            # Recommendation with model error detection (only when market odds exist)
            model_error <- if (odds_present) {
              is_prop_model_error(p_over, p_under, over_odds, under_odds, is_two_sided = TRUE)
            } else {
              FALSE
            }
            rec <- if (odds_present) {
              get_prop_recommendation(ev_over, ev_under, model_error = model_error)
            } else {
              "PASS"
            }

            results_list[[length(results_list) + 1]] <- tibble::tibble(
              player = qb_name,
              position = "QB",
              team = qb_team,
              matchup = paste0(away_team, " @ ", home_team),
              prop_type = "passing_yards",
              line = line,
              line_over = line_over,
              line_under = line_under,
              projection = projection,
              p_over = round(p_over, 4),
              p_under = round(p_under, 4),
              p_push = round(p_push, 4),
              over_odds = over_odds,
              under_odds = under_odds,
              book = if (!is.null(market_line)) market_line$book else NA_character_,
              dk_line = if (!is.null(market_line_dk)) market_line_dk$line else NA_real_,
              dk_line_over = if (!is.null(market_line_dk)) market_line_dk$line_over else NA_real_,
              dk_line_under = if (!is.null(market_line_dk)) market_line_dk$line_under else NA_real_,
              dk_over_odds = if (!is.null(market_line_dk)) market_line_dk$over_odds else NA_real_,
              dk_under_odds = if (!is.null(market_line_dk)) market_line_dk$under_odds else NA_real_,
              fd_line = if (!is.null(market_line_fd)) market_line_fd$line else NA_real_,
              fd_line_over = if (!is.null(market_line_fd)) market_line_fd$line_over else NA_real_,
              fd_line_under = if (!is.null(market_line_fd)) market_line_fd$line_under else NA_real_,
              fd_over_odds = if (!is.null(market_line_fd)) market_line_fd$over_odds else NA_real_,
              fd_under_odds = if (!is.null(market_line_fd)) market_line_fd$under_odds else NA_real_,
              line_source = line_source,
              odds_source = odds_source,
              ev_over = round(ev_over, 4),
              ev_under = round(ev_under, 4),
              recommendation = rec,
              correlation_with_game = rho
            )
          }, error = function(e) {
            log_prop_error("QB", i, e)
          })
        }
      }
    }

    if (prop_type == "rushing") {
      rushers <- tryCatch({
        players %>%
          dplyr::filter(position %in% c("RB", "QB"), !is.na(avg_rushing_yards), avg_rushing_yards > 10)
      }, error = function(e) tibble::tibble())

      if (nrow(rushers) > 0) {
        for (i in seq_len(nrow(rushers))) {
          tryCatch({
            player <- rushers[i, ]
            pl_name <- as.character(player$player_name[1])
            pl_pos <- as.character(player$position[1])
            pl_team <- as.character(player$recent_team[1])
            pl_rushing <- as.numeric(player$avg_rushing_yards[1])

            rho <- get_game_correlation(pl_pos, "rushing")
            # Scale SD proportionally to baseline (CV ~0.40 for rushing)
            baseline_sd <- resolve_sd(player, "sd_rushing_yards", max(pl_rushing * 0.40, 10))

            sim_values <- simulate_correlated_prop(
              baseline = pl_rushing,
              sd = baseline_sd,
              z_game = z_game,
              rho = rho,
              n_trials = n_trials,
              distribution = "normal"
            )

            # Model projection
            projection <- round(median(sim_values), 1)

            # Get market line from API when available; otherwise derive from simulation
            market_line <- get_market_line_for_books(pl_name, "rushing_yards", sim_values = sim_values)
            market_line_dk <- get_market_line_for_books(pl_name, "rushing_yards", books = "draftkings")
            market_line_fd <- get_market_line_for_books(pl_name, "rushing_yards", books = "fanduel")

            resolved <- resolve_two_way_market(sim_values, market_line)
            line <- resolved$line
            line_over <- resolved$line_over
            line_under <- resolved$line_under
            line_source <- resolved$line_source
            over_odds <- resolved$over_odds
            under_odds <- resolved$under_odds
            odds_source <- resolved$odds_source
            p_over <- resolved$p_over
            p_under <- resolved$p_under
            p_push <- resolved$p_push
            p_push_over <- resolved$p_push_over
            p_push_under <- resolved$p_push_under
            keep_draws(pl_name, pl_team, pl_pos, "rushing_yards", sim_values, line)

            dec_over <- ifelse(
              is.finite(over_odds),
              ifelse(over_odds >= 0, 1 + over_odds/100, 1 + 100/abs(over_odds)),
              NA_real_
            )
            dec_under <- ifelse(
              is.finite(under_odds),
              ifelse(under_odds >= 0, 1 + under_odds/100, 1 + 100/abs(under_odds)),
              NA_real_
            )
            ev_over <- ifelse(
              is.finite(dec_over),
              p_over * (dec_over - 1) - (1 - p_over - p_push_over),
              NA_real_
            )
            ev_under <- ifelse(
              is.finite(dec_under),
              p_under * (dec_under - 1) - (1 - p_under - p_push_under),
              NA_real_
            )

            odds_present <- isTRUE(
              length(over_odds) > 0 && length(under_odds) > 0 &&
                is.finite(over_odds[1]) && is.finite(under_odds[1])
            )
            model_error <- if (odds_present) {
              is_prop_model_error(p_over, p_under, over_odds, under_odds, is_two_sided = TRUE)
            } else {
              FALSE
            }
            rec <- if (odds_present) {
              get_prop_recommendation(ev_over, ev_under, model_error = model_error)
            } else {
              "PASS"
            }

            results_list[[length(results_list) + 1]] <- tibble::tibble(
              player = pl_name,
              position = pl_pos,
              team = pl_team,
              matchup = paste0(away_team, " @ ", home_team),
              prop_type = "rushing_yards",
              line = line,
              line_over = line_over,
              line_under = line_under,
              projection = projection,
              p_over = round(p_over, 4),
              p_under = round(p_under, 4),
              p_push = round(p_push, 4),
              over_odds = over_odds,
              under_odds = under_odds,
              book = if (!is.null(market_line)) market_line$book else NA_character_,
              dk_line = if (!is.null(market_line_dk)) market_line_dk$line else NA_real_,
              dk_line_over = if (!is.null(market_line_dk)) market_line_dk$line_over else NA_real_,
              dk_line_under = if (!is.null(market_line_dk)) market_line_dk$line_under else NA_real_,
              dk_over_odds = if (!is.null(market_line_dk)) market_line_dk$over_odds else NA_real_,
              dk_under_odds = if (!is.null(market_line_dk)) market_line_dk$under_odds else NA_real_,
              fd_line = if (!is.null(market_line_fd)) market_line_fd$line else NA_real_,
              fd_line_over = if (!is.null(market_line_fd)) market_line_fd$line_over else NA_real_,
              fd_line_under = if (!is.null(market_line_fd)) market_line_fd$line_under else NA_real_,
              fd_over_odds = if (!is.null(market_line_fd)) market_line_fd$over_odds else NA_real_,
              fd_under_odds = if (!is.null(market_line_fd)) market_line_fd$under_odds else NA_real_,
              line_source = line_source,
              odds_source = odds_source,
              ev_over = round(ev_over, 4),
              ev_under = round(ev_under, 4),
              recommendation = rec,
              correlation_with_game = rho
            )
          }, error = function(e) {
            log_prop_error("rusher", i, e)
          })
        }
      }
    }

    if (prop_type == "receiving") {
      receivers <- tryCatch({
        players %>%
          dplyr::filter(position %in% c("WR", "TE", "RB"), !is.na(avg_receiving_yards), avg_receiving_yards > 10)
      }, error = function(e) tibble::tibble())

      if (nrow(receivers) > 0) {
        for (i in seq_len(nrow(receivers))) {
          tryCatch({
            player <- receivers[i, ]
            pl_name <- as.character(player$player_name[1])
            pl_pos <- as.character(player$position[1])
            pl_team <- as.character(player$recent_team[1])
            pl_receiving <- as.numeric(player$avg_receiving_yards[1])

            rho <- get_game_correlation(pl_pos, "receiving")

            # Scale SD proportionally to baseline (CV ~0.35 for receiving)
            baseline_sd <- resolve_sd(player, "sd_receiving_yards", max(pl_receiving * 0.35, 8))

            sim_values <- simulate_correlated_prop(
              baseline = pl_receiving,
              sd = baseline_sd,
              z_game = z_game,
              rho = rho,
              n_trials = n_trials,
              distribution = "normal"
            )

            # Model projection
            projection <- round(median(sim_values), 1)

            # Get market line from API when available; otherwise derive from simulation
            market_line <- get_market_line_for_books(pl_name, "receiving_yards", sim_values = sim_values)
            market_line_dk <- get_market_line_for_books(pl_name, "receiving_yards", books = "draftkings")
            market_line_fd <- get_market_line_for_books(pl_name, "receiving_yards", books = "fanduel")

            resolved <- resolve_two_way_market(sim_values, market_line)
            line <- resolved$line
            line_over <- resolved$line_over
            line_under <- resolved$line_under
            line_source <- resolved$line_source
            over_odds <- resolved$over_odds
            under_odds <- resolved$under_odds
            odds_source <- resolved$odds_source
            p_over <- resolved$p_over
            p_under <- resolved$p_under
            p_push <- resolved$p_push
            p_push_over <- resolved$p_push_over
            p_push_under <- resolved$p_push_under
            keep_draws(pl_name, pl_team, pl_pos, "receiving_yards", sim_values, line)

            dec_over <- ifelse(
              is.finite(over_odds),
              ifelse(over_odds >= 0, 1 + over_odds/100, 1 + 100/abs(over_odds)),
              NA_real_
            )
            dec_under <- ifelse(
              is.finite(under_odds),
              ifelse(under_odds >= 0, 1 + under_odds/100, 1 + 100/abs(under_odds)),
              NA_real_
            )
            ev_over <- ifelse(
              is.finite(dec_over),
              p_over * (dec_over - 1) - (1 - p_over - p_push_over),
              NA_real_
            )
            ev_under <- ifelse(
              is.finite(dec_under),
              p_under * (dec_under - 1) - (1 - p_under - p_push_under),
              NA_real_
            )

            odds_present <- isTRUE(
              length(over_odds) > 0 && length(under_odds) > 0 &&
                is.finite(over_odds[1]) && is.finite(under_odds[1])
            )
            model_error <- if (odds_present) {
              is_prop_model_error(p_over, p_under, over_odds, under_odds, is_two_sided = TRUE)
            } else {
              FALSE
            }
            rec <- if (odds_present) {
              get_prop_recommendation(ev_over, ev_under, model_error = model_error)
            } else {
              "PASS"
            }

            results_list[[length(results_list) + 1]] <- tibble::tibble(
              player = pl_name,
              position = pl_pos,
              team = pl_team,
              matchup = paste0(away_team, " @ ", home_team),
              prop_type = "receiving_yards",
              line = line,
              line_over = line_over,
              line_under = line_under,
              projection = projection,
              p_over = round(p_over, 4),
              p_under = round(p_under, 4),
              p_push = round(p_push, 4),
              over_odds = over_odds,
              under_odds = under_odds,
              book = if (!is.null(market_line)) market_line$book else NA_character_,
              dk_line = if (!is.null(market_line_dk)) market_line_dk$line else NA_real_,
              dk_line_over = if (!is.null(market_line_dk)) market_line_dk$line_over else NA_real_,
              dk_line_under = if (!is.null(market_line_dk)) market_line_dk$line_under else NA_real_,
              dk_over_odds = if (!is.null(market_line_dk)) market_line_dk$over_odds else NA_real_,
              dk_under_odds = if (!is.null(market_line_dk)) market_line_dk$under_odds else NA_real_,
              fd_line = if (!is.null(market_line_fd)) market_line_fd$line else NA_real_,
              fd_line_over = if (!is.null(market_line_fd)) market_line_fd$line_over else NA_real_,
              fd_line_under = if (!is.null(market_line_fd)) market_line_fd$line_under else NA_real_,
              fd_over_odds = if (!is.null(market_line_fd)) market_line_fd$over_odds else NA_real_,
              fd_under_odds = if (!is.null(market_line_fd)) market_line_fd$under_odds else NA_real_,
              line_source = line_source,
              odds_source = odds_source,
              ev_over = round(ev_over, 4),
              ev_under = round(ev_under, 4),
              recommendation = rec,
              correlation_with_game = rho
            )
          }, error = function(e) {
            log_prop_error("receiver", i, e)
          })
        }
      }
    }

    if (prop_type == "receptions") {
      receivers <- tryCatch({
        players %>%
          dplyr::filter(position %in% c("WR", "TE", "RB"), !is.na(avg_receptions), avg_receptions > 1)
      }, error = function(e) tibble::tibble())

      if (nrow(receivers) > 0) {
        for (i in seq_len(nrow(receivers))) {
          tryCatch({
            player <- receivers[i, ]
            pl_name <- as.character(player$player_name[1])
            pl_pos <- as.character(player$position[1])
            pl_team <- as.character(player$recent_team[1])
            pl_receptions <- as.numeric(player$avg_receptions[1])

            rho <- get_game_correlation(pl_pos, "receiving")

            baseline_sd <- resolve_sd(player, "sd_receptions", max(pl_receptions * 0.60, 1))

            sim_values <- simulate_correlated_prop(
              baseline = pl_receptions,
              sd = baseline_sd,
              z_game = z_game,
              rho = rho,
              n_trials = n_trials,
              distribution = "poisson"
            )

            projection <- round(median(sim_values), 2)

            market_line <- get_market_line_for_books(pl_name, "receptions", sim_values = sim_values)
            market_line_dk <- get_market_line_for_books(pl_name, "receptions", books = "draftkings")
            market_line_fd <- get_market_line_for_books(pl_name, "receptions", books = "fanduel")

            resolved <- resolve_two_way_market(sim_values, market_line)
            line <- resolved$line
            line_over <- resolved$line_over
            line_under <- resolved$line_under
            line_source <- resolved$line_source
            over_odds <- resolved$over_odds
            under_odds <- resolved$under_odds
            odds_source <- resolved$odds_source
            p_over <- resolved$p_over
            p_under <- resolved$p_under
            p_push <- resolved$p_push
            p_push_over <- resolved$p_push_over
            p_push_under <- resolved$p_push_under
            keep_draws(pl_name, pl_team, pl_pos, "receptions", sim_values, line)

            dec_over <- ifelse(
              is.finite(over_odds),
              ifelse(over_odds >= 0, 1 + over_odds/100, 1 + 100/abs(over_odds)),
              NA_real_
            )
            dec_under <- ifelse(
              is.finite(under_odds),
              ifelse(under_odds >= 0, 1 + under_odds/100, 1 + 100/abs(under_odds)),
              NA_real_
            )
            ev_over <- ifelse(
              is.finite(dec_over),
              p_over * (dec_over - 1) - (1 - p_over - p_push_over),
              NA_real_
            )
            ev_under <- ifelse(
              is.finite(dec_under),
              p_under * (dec_under - 1) - (1 - p_under - p_push_under),
              NA_real_
            )

            odds_present <- isTRUE(
              length(over_odds) > 0 && length(under_odds) > 0 &&
                is.finite(over_odds[1]) && is.finite(under_odds[1])
            )
            model_error <- if (odds_present) {
              is_prop_model_error(p_over, p_under, over_odds, under_odds, is_two_sided = TRUE)
            } else {
              FALSE
            }
            rec <- if (odds_present) {
              get_prop_recommendation(ev_over, ev_under, model_error = model_error)
            } else {
              "PASS"
            }

            results_list[[length(results_list) + 1]] <- tibble::tibble(
              player = pl_name,
              position = pl_pos,
              team = pl_team,
              matchup = paste0(away_team, " @ ", home_team),
              prop_type = "receptions",
              line = line,
              line_over = line_over,
              line_under = line_under,
              projection = projection,
              p_over = round(p_over, 4),
              p_under = round(p_under, 4),
              p_push = round(p_push, 4),
              over_odds = over_odds,
              under_odds = under_odds,
              book = if (!is.null(market_line)) market_line$book else NA_character_,
              dk_line = if (!is.null(market_line_dk)) market_line_dk$line else NA_real_,
              dk_line_over = if (!is.null(market_line_dk)) market_line_dk$line_over else NA_real_,
              dk_line_under = if (!is.null(market_line_dk)) market_line_dk$line_under else NA_real_,
              dk_over_odds = if (!is.null(market_line_dk)) market_line_dk$over_odds else NA_real_,
              dk_under_odds = if (!is.null(market_line_dk)) market_line_dk$under_odds else NA_real_,
              fd_line = if (!is.null(market_line_fd)) market_line_fd$line else NA_real_,
              fd_line_over = if (!is.null(market_line_fd)) market_line_fd$line_over else NA_real_,
              fd_line_under = if (!is.null(market_line_fd)) market_line_fd$line_under else NA_real_,
              fd_over_odds = if (!is.null(market_line_fd)) market_line_fd$over_odds else NA_real_,
              fd_under_odds = if (!is.null(market_line_fd)) market_line_fd$under_odds else NA_real_,
              line_source = line_source,
              odds_source = odds_source,
              ev_over = round(ev_over, 4),
              ev_under = round(ev_under, 4),
              recommendation = rec,
              correlation_with_game = rho
            )
          }, error = function(e) {
            log_prop_error("receptions", i, e)
          })
        }
      }
    }

    if (prop_type == "td") {
      skill_players <- tryCatch({
        players %>%
          dplyr::filter(position %in% c("QB", "RB", "WR", "TE"), !is.na(avg_touchdowns))
      }, error = function(e) tibble::tibble())

      if (nrow(skill_players) > 0) {
        for (i in seq_len(nrow(skill_players))) {
          tryCatch({
            player <- skill_players[i, ]
            pl_name <- as.character(player$player_name[1])
            pl_pos <- as.character(player$position[1])
            pl_team <- as.character(player$recent_team[1])
            # Use scoring TDs (rush+recv) for anytime TD, fall back to avg_touchdowns
            pl_td <- if ("avg_scoring_tds" %in% names(player) && !is.na(player$avg_scoring_tds[1])) {
              as.numeric(player$avg_scoring_tds[1])
            } else {
              as.numeric(player$avg_touchdowns[1])
            }

            # Position-specific defaults for scoring TDs
            if (is.na(pl_td) || pl_td <= 0) {
              pl_td <- switch(pl_pos,
                QB = 0.15,   # ~15% of games QB rushes for TD
                RB = 0.40,   # ~40% of games RB scores
                WR = 0.30,   # ~30% of games WR scores
                TE = 0.20,   # ~20% of games TE scores
                0.25
              )
            }

            rho <- get_game_correlation(pl_pos, "td")

            sim_values <- simulate_correlated_prop(
              baseline = pl_td,
              sd = pl_td * 0.5,  # High variance for TDs
              z_game = z_game,
              rho = rho,
              n_trials = n_trials,
              distribution = "negbin"
            )

            p_anytime <- mean(sim_values >= 1)
            keep_draws(pl_name, pl_team, pl_pos, "anytime_td", sim_values, 0.5)

            # Get market odds for anytime TD from API
            market_td <- get_market_line_for_books(pl_name, "anytime_td", p_yes = p_anytime)
            market_td_dk <- get_market_line_for_books(pl_name, "anytime_td", books = "draftkings")
            market_td_fd <- get_market_line_for_books(pl_name, "anytime_td", books = "fanduel")

            if (!is.null(market_td)) {
              anytime_odds <- market_td$over_odds  # Yes odds for TD
              line_td <- market_td$line
              line_over <- market_td$line_over
              line_under <- market_td$line_under
              if (length(anytime_odds) > 1) anytime_odds <- anytime_odds[1]
              if (length(line_td) > 1) line_td <- line_td[1]
              if (length(line_over) > 1) line_over <- line_over[1]
              if (length(line_under) > 1) line_under <- line_under[1]
            } else {
              anytime_odds <- NA_real_
              if (allow_model_odds && exists("derive_one_way_odds_from_prob", mode = "function")) {
                anytime_odds <- derive_one_way_odds_from_prob(p_anytime, vig = market_vig)
              }
              line_td <- 0.5
              line_over <- line_td
              line_under <- line_td
            }

            dec_odds <- ifelse(
              is.finite(anytime_odds),
              ifelse(anytime_odds >= 0, 1 + anytime_odds/100, 1 + 100/abs(anytime_odds)),
              NA_real_
            )
            ev_anytime <- ifelse(
              is.finite(dec_odds),
              p_anytime * (dec_odds - 1) - (1 - p_anytime),
              NA_real_
            )

            odds_present <- isTRUE(length(anytime_odds) > 0 && is.finite(anytime_odds[1]))
            model_error <- if (odds_present) {
              is_prop_model_error(p_anytime, 1 - p_anytime, anytime_odds, NA_real_, is_two_sided = FALSE)
            } else {
              FALSE
            }
            rec <- if (odds_present) {
              get_prop_recommendation(ev_anytime, ev_under = NA_real_, model_error = model_error)
            } else {
              "PASS"
            }
            if (identical(rec, "OVER")) {
              rec <- "BET"
            }

            results_list[[length(results_list) + 1]] <- tibble::tibble(
              player = pl_name,
              position = pl_pos,
              team = pl_team,
              matchup = paste0(away_team, " @ ", home_team),
              prop_type = "anytime_td",
              line = line_td,
              line_over = line_over,
              line_under = line_under,
              projection = round(p_anytime, 3),  # Probability of 1+ TD (not expected count)
              p_over = round(p_anytime, 4),
              p_under = round(1 - p_anytime, 4),
              over_odds = anytime_odds,
              under_odds = NA_real_,  # TD props don't have "No" odds typically
              book = if (!is.null(market_td)) market_td$book else NA_character_,
              dk_line = if (!is.null(market_td_dk)) market_td_dk$line else NA_real_,
              dk_line_over = if (!is.null(market_td_dk)) market_td_dk$line_over else NA_real_,
              dk_line_under = if (!is.null(market_td_dk)) market_td_dk$line_under else NA_real_,
              dk_over_odds = if (!is.null(market_td_dk)) market_td_dk$over_odds else NA_real_,
              dk_under_odds = if (!is.null(market_td_dk)) market_td_dk$under_odds else NA_real_,
              fd_line = if (!is.null(market_td_fd)) market_td_fd$line else NA_real_,
              fd_line_over = if (!is.null(market_td_fd)) market_td_fd$line_over else NA_real_,
              fd_line_under = if (!is.null(market_td_fd)) market_td_fd$line_under else NA_real_,
              fd_over_odds = if (!is.null(market_td_fd)) market_td_fd$over_odds else NA_real_,
              fd_under_odds = if (!is.null(market_td_fd)) market_td_fd$under_odds else NA_real_,
              line_source = ifelse(!is.null(market_td), "market", "model"),
              odds_source = ifelse(!is.null(market_td),
                                    "market",
                                    ifelse(allow_model_odds, "model", "missing")),
              ev_over = round(ev_anytime, 4),
              ev_under = NA_real_,
              recommendation = rec,
              correlation_with_game = rho
            )
          }, error = function(e) {
            message(sprintf("    Skipping TD player %d: %s", i, e$message))
          })
        }
      }
    }
  }

  if (length(results_list) > 0) {
    res <- dplyr::bind_rows(results_list)
    reason <- vapply(paste(res$player, res$prop_type, sep = "|"), function(k) {
      if (is.null(unpriced_log[[k]])) "" else unpriced_log[[k]]
    }, character(1), USE.NAMES = FALSE)
    reason[res$odds_source == "market"] <- ""
    reason[res$odds_source != "market" & !nzchar(reason)] <- "Market odds missing"
    res$unpriced_reason <- reason
    from_quote <- function(field, empty) {
      vapply(paste(res$player, res$prop_type, sep = "|"), function(k) {
        v <- quote_log[[k]][[field]]
        if (is.null(v) || length(v) != 1 || is.na(v)) empty else v
      }, empty, USE.NAMES = FALSE)
    }
    res$mkt_fair_over <- from_quote("fair_over", NA_real_)
    res$price_venue <- from_quote("venue", NA_character_)
    res$quote_captured_at <- as.POSIXct(from_quote("captured_at", NA_real_), origin = "1970-01-01", tz = "UTC")
    if (length(draw_log)) attr(res, "draws") <- draw_log
    res
  } else {
    tibble::tibble()
  }
}

# =============================================================================
# GOVERNANCE: SIDE, TIER AND STAKE TOGETHER (audit P1, P2, P3; rule M11)
# =============================================================================

#' Decide every prop row once: side, tier and stake together
#'
#' The side is the one with the larger EV among sides that have a market price; its probability and
#' price feed apply_bet_governance(). A row is a bet exactly when its final stake is above zero. A row
#' that is not priced from the market (`priced = FALSE`) has no EV, no side and no bet; its pass reason
#' is `unpriced_reason`, or "Market odds missing/placeholder" when none was recorded.
#'
#' @param ev_over,ev_under Model EV per unit staked on each side (NA allowed)
#' @param p_over,p_under Model probability of each side
#' @param over_odds,under_odds American prices of each side (effective prices, net of fees)
#' @param priced TRUE where the prices come from the market
#' @param unpriced_reason Why a row is unpriced ("" otherwise)
#' @param one_sided TRUE for Yes-only markets (anytime TD); the Under is never taken
#' @param model_error TRUE where the row failed its validity checks
#' @param min_stake,kelly_fraction,max_stake,max_edge Passed to apply_bet_governance(); min_stake must be > 0
#' @param min_edge A priced row whose chosen side's EV is at or below this is a pass, "Edge
#'   below minimum", whatever Kelly would stake (props_config.R PROP_MIN_BET_EDGE; final review I4)
#' @return Tibble: side, tier, recommendation, edge_quality, ev_over, ev_under, raw_kelly_pct,
#'   capped_stake_pct, final_stake_pct, pass_reason
govern_prop_rows <- function(ev_over, ev_under, p_over, p_under, over_odds, under_odds,
                             priced = TRUE, unpriced_reason = "", one_sided = FALSE,
                             model_error = FALSE,
                             min_stake = 0.01, kelly_fraction = 0.125, max_stake = 0.02, max_edge = 0.10,
                             min_edge = 0.02) {
  if (!is.finite(min_stake) || min_stake <= 0) {
    stop("govern_prop_rows: min_stake must be > 0 (a stake above zero is what makes a row a bet)", call. = FALSE)
  }
  n <- length(ev_over)
  num <- function(x) rep_len(suppressWarnings(as.numeric(x)), n)
  lgl <- function(x) {
    x <- rep_len(as.logical(x), n)
    x[is.na(x)] <- FALSE
    x
  }
  ev_o <- num(ev_over)
  ev_u <- num(ev_under)
  p_o <- num(p_over)
  p_u <- num(p_under)
  odds_o <- num(over_odds)
  odds_u <- num(under_odds)
  priced <- lgl(priced)
  one_sided <- lgl(one_sided)
  model_error <- lgl(model_error)
  reason_in <- rep_len(as.character(unpriced_reason), n)
  reason_in[is.na(reason_in)] <- ""

  # M11: no market price, no EV
  ev_o[!priced] <- NA_real_
  ev_u[!priced] <- NA_real_
  ev_u[one_sided] <- NA_real_

  has_o <- is.finite(ev_o) & is.finite(odds_o)
  has_u <- is.finite(ev_u) & is.finite(odds_u)
  take_u <- has_u & (!has_o | ev_u > ev_o)
  take_o <- has_o & !take_u
  side <- ifelse(take_u, "UNDER", ifelse(take_o, ifelse(one_sided, "YES", "OVER"), "NONE"))
  ev <- ifelse(take_u, ev_u, ifelse(take_o, ev_o, NA_real_))
  prob <- ifelse(take_u, p_u, ifelse(take_o, p_o, NA_real_))
  odds <- ifelse(take_u, odds_u, ifelse(take_o, odds_o, NA_real_))

  gov <- apply_bet_governance(
    ev = ev, prob = prob, odds = odds,
    min_stake = min_stake, kelly_fraction = kelly_fraction, max_stake = max_stake, max_edge = max_edge
  )

  pass_reason <- gov$pass_reason
  # The minimum edge comes before the stake: a short price can make Kelly stake on 1.9% EV
  below_edge <- priced & is.finite(ev) & ev > 0 & ev <= min_edge &
    (pass_reason == "" | grepl("^Stake below", pass_reason))
  pass_reason[below_edge] <- "Edge below minimum"
  pass_reason[!priced] <- ifelse(nzchar(reason_in[!priced]), reason_in[!priced],
                                 "Market odds missing/placeholder")
  pass_reason[model_error] <- "Model error"

  final_stake <- ifelse(pass_reason == "", gov$capped_stake_pct, 0)
  tier <- ifelse(model_error, "model_error",
                 ifelse(pass_reason == "", "bet",
                        ifelse(grepl("^Edge too large", pass_reason), "review", "pass")))
  recommendation <- ifelse(tier == "bet", ifelse(side == "YES", "BET", side),
                           ifelse(tier == "review", "REVIEW",
                                  ifelse(tier == "model_error", "MODEL ERROR", "PASS")))
  edge_quality <- ifelse(
    recommendation == "PASS", "Pass",
    ifelse(recommendation == "REVIEW", "Review",
           ifelse(recommendation == "MODEL ERROR", "MODEL ERROR",
                  classify_prop_edge_quality(ev_o, ev_u, recommendation)))
  )

  tibble::tibble(
    side = side,
    tier = tier,
    recommendation = recommendation,
    edge_quality = edge_quality,
    ev_over = ev_o,
    ev_under = ev_u,
    raw_kelly_pct = gov$raw_kelly_pct,
    capped_stake_pct = gov$capped_stake_pct,
    final_stake_pct = final_stake,
    pass_reason = pass_reason
  )
}

# =============================================================================
# MAIN PIPELINE FUNCTION
# =============================================================================

#' Run correlated player props for all games
#'
#' Main entry point for generating player props that are correlated
#' with game simulation outcomes.
#'
#' @param game_sim_results List of game simulation results (from NFLsimulation.R)
#' @param box_trials Whole simulated games to keep per player, in attr(result, "draws");
#'   0 keeps none. Above 0 it needs R/box_scores.R. No draw or result changes with it.
#'   Each element should have: game_id, home_team, away_team, and simulation vectors
#' @param schedule_data Schedule data with game info
#' @param prop_types Vector of prop types to generate
#' @param season Season year
#' @return Tibble with all player prop projections
#'
#' @examples
#' \dontrun{
#'   # After running NFLsimulation.R
#'   props <- run_correlated_props(
#'     game_sim_results = last_simulation_results,
#'     schedule_data = schedule_clean,
#'     prop_types = c("passing", "rushing", "receiving", "receptions", "td")
#'   )
#' }
#'
#' @export
run_correlated_props <- function(game_sim_results, schedule_data = NULL,
                                  prop_types = c("passing", "rushing", "receiving", "receptions", "td"),
                                  season = NULL, prop_odds_cache = NULL, players = NULL,
                                  now = Sys.time(), box_trials = 0L) {

  message("\n=== Running Correlated Player Props ===")

  # Determine season
  if (is.null(season)) {
    season <- as.integer(format(Sys.Date(), "%Y"))
    if (as.integer(format(Sys.Date(), "%m")) < 9) {
      season <- season - 1
    }
  }

  # If schedule_data provided, use it to get game list
  if (!is.null(schedule_data) && nrow(schedule_data) > 0) {
    games <- schedule_data %>%
      dplyr::select(
        game_id = dplyr::any_of(c("game_id", "gameId")),
        home_team = dplyr::any_of(c("home_team", "homeTeam")),
        away_team = dplyr::any_of(c("away_team", "awayTeam")),
        week = dplyr::any_of("week"),
        gameday = dplyr::any_of("gameday"),
        gametime = dplyr::any_of("gametime"),
        # run_week.R passes games_ready, which has the Eastern date and time under these names
        game_date = dplyr::any_of("game_date"),
        kickoff_time_raw = dplyr::any_of("kickoff_time_raw")
      ) %>%
      dplyr::distinct()
  } else if (!is.null(game_sim_results) && length(game_sim_results) > 0) {
    # Extract games from simulation results
    games <- tibble::tibble(
      game_id = names(game_sim_results),
      home_team = sapply(game_sim_results, function(x) x$home_team),
      away_team = sapply(game_sim_results, function(x) x$away_team)
    )
  } else {
    warning("No schedule data or simulation results provided")
    return(tibble::tibble())
  }

  message(sprintf("Processing %d games for player props...", nrow(games)))

  # Load prop odds once (if enabled and not supplied)
  use_prop_odds <- is.null(prop_odds_cache)
  if (exists("USE_REAL_PROP_ODDS") && !isTRUE(USE_REAL_PROP_ODDS)) {
    use_prop_odds <- FALSE
  }
  if (use_prop_odds) {
    prop_odds_cache <- tryCatch({
      if (exists("resolve_prop_odds_cache", mode = "function")) {
        resolve_prop_odds_cache()
      } else {
        NULL
      }
    }, error = function(e) {
      message(sprintf("  Prop odds source unavailable: %s", e$message))
      NULL
    })
  }
  if (is.null(prop_odds_cache)) {
    message("  Prop odds unavailable - using model-derived lines/odds")
  }

  all_props <- list()
  all_draws <- list()

  for (i in seq_len(nrow(games))) {
    game <- games[i, ]

    # Get game simulation if available
    game_sim <- if (!is.null(game_sim_results) && game$game_id %in% names(game_sim_results)) {
      game_sim_results[[game$game_id]]
    } else {
      NULL
    }

    message(sprintf("  [%d/%d] %s @ %s", i, nrow(games), game$away_team, game$home_team))

    game_week <- if ("week" %in% names(game)) game$week else if (!is.null(game_sim$week)) game_sim$week else NA
    game_props <- tryCatch({
      run_game_props(
        game_sim = game_sim,
        home_team = game$home_team,
        away_team = game$away_team,
        season = season,
        prop_types = prop_types,
        prop_odds_cache = prop_odds_cache,
        game_id = game$game_id,
        # nflverse's gameday/gametime, else games_ready's game_date/kickoff_time_raw (both
        # Eastern; final review C1). games_ready$kickoff_utc is not used: it holds the Eastern
        # wall-clock time labelled UTC (an engine bug, output audit F14).
        kickoff = prop_kickoff_utc(
          if ("gameday" %in% names(game) && !is.na(game$gameday)) game$gameday
          else if ("game_date" %in% names(game)) format(as.Date(game$game_date), "%Y-%m-%d") else NA,
          if ("gametime" %in% names(game) && !is.na(game$gametime)) game$gametime
          else if ("kickoff_time_raw" %in% names(game)) game$kickoff_time_raw else NA
        ),
        week = if (is.na(game_week)) NULL else as.integer(game_week),
        players = if (is.null(players)) NULL else players[players$recent_team %in% c(game$home_team, game$away_team), , drop = FALSE],
        now = now,
        box_trials = box_trials
      )
    }, error = function(e) {
      warning(sprintf("Failed to generate props for %s: %s", game$game_id, e$message))
      tibble::tibble()
    })

    if (nrow(game_props) > 0) {
      all_draws[[as.character(game$game_id)]] <- attr(game_props, "draws")
      game_props$game_id <- game$game_id
      all_props[[length(all_props) + 1]] <- game_props
    }
  }

  if (length(all_props) > 0) {
    results <- dplyr::bind_rows(all_props)
    message(sprintf("\nGenerated %d player prop recommendations", nrow(results)))


    # One decision per row: side, tier and stake together (audit P1, P2, P3). A row without a market
    # price keeps NA EV and the reason Task 3 recorded (rule M11). TD props are Yes-only.
    gov <- govern_prop_rows(
      ev_over = results$ev_over, ev_under = results$ev_under,
      p_over = results$p_over, p_under = results$p_under,
      over_odds = results$over_odds, under_odds = results$under_odds,
      priced = results$odds_source == "market",
      unpriced_reason = if ("unpriced_reason" %in% names(results)) results$unpriced_reason else "",
      one_sided = results$prop_type == "anytime_td",
      model_error = results$recommendation == "MODEL ERROR",
      kelly_fraction = get0("KELLY_FRACTION", ifnotfound = 0.125, inherits = TRUE),
      max_stake = get0("MAX_STAKE", ifnotfound = 0.02, inherits = TRUE),
      max_edge = get0("MAX_EDGE", ifnotfound = 0.10, inherits = TRUE),
      min_edge = get0("PROP_MIN_BET_EDGE", ifnotfound = 0.02, inherits = TRUE)
    )
    results <- results %>%
      dplyr::mutate(
        ev_over = gov$ev_over,
        ev_under = gov$ev_under,
        recommendation = gov$recommendation,
        side = gov$side,
        tier = gov$tier,
        `Raw Kelly (%)` = gov$raw_kelly_pct,
        `Capped Stake (%)` = gov$capped_stake_pct,
        `Final Stake (%)` = gov$final_stake_pct,
        `Pass Reason` = gov$pass_reason,
        edge_quality = gov$edge_quality,
        # Get the relevant EV for classification (ev_over for both yard props and TDs)
        .ev_for_quality = dplyr::coalesce(pmax(ev_over, ev_under, na.rm = TRUE), ev_over),
        # Document why positive EV can still show PASS (2% minimum edge threshold)
        edge_note = dplyr::case_when(
          recommendation == "PASS" & !is.na(.ev_for_quality) & .ev_for_quality > 0 & .ev_for_quality <= PROP_MIN_BET_EDGE ~ "Edge < 2%",
          recommendation == "PASS" & !is.na(.ev_for_quality) & .ev_for_quality > PROP_EDGE_BIN_HIGH_MAX ~ "Blocked (>10%)",
          recommendation == "REVIEW" & !is.na(.ev_for_quality) & .ev_for_quality > PROP_EDGE_BIN_HIGH_MAX ~ "Review (>10%)",
          recommendation == "PASS" & !is.na(.ev_for_quality) & .ev_for_quality <= 0 ~ "Negative EV",
          TRUE ~ ""
        )
      ) %>%
      dplyr::select(-.ev_for_quality)

    require_market_odds <- isTRUE(if (exists("PROP_REQUIRE_MARKET_ODDS")) PROP_REQUIRE_MARKET_ODDS else FALSE)
    if (require_market_odds) {
      market_only <- results %>% dplyr::filter(.data$odds_source == "market")
      if (nrow(market_only) > 0) {
        message(sprintf("Filtered props to market odds only (%d of %d rows).",
                        nrow(market_only), nrow(results)))
        results <- market_only
      } else {
        message("PROP_REQUIRE_MARKET_ODDS=TRUE but no market odds found; retaining model rows.")
      }
    }

    # set last: dplyr verbs above need not keep attributes
    if (length(all_draws)) {
      attr(results, "draws") <- all_draws
      attr(results, "quotes") <- prop_odds_cache
    }
    results
  } else {
    message("No player props generated")
    tibble::tibble()
  }
}

#' Get positive EV props only
#'
#' @param props_results Output from run_correlated_props()
#' @param min_ev Minimum EV threshold
#' @return Filtered tibble
#' @export
get_positive_ev_props <- function(props_results, min_ev = 0.02) {
  props_results %>%
    dplyr::filter(
      (ev_over > min_ev & recommendation %in% c("OVER", "BET")) |
      (!is.na(ev_under) & ev_under > min_ev & recommendation == "UNDER")
    ) %>%
    dplyr::arrange(dplyr::desc(pmax(ev_over, ev_under, na.rm = TRUE)))
}
