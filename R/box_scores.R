# =============================================================================
# Box scores: whole simulated games, and the prices a run saw, for the weekly bundle
# =============================================================================
# R/correlated_props.R draws every player's numbers on the same trial index as the game
# score, so one trial is one consistent game. With `box_trials` set, run_correlated_props()
# keeps the first `box_trials` trials of each player in attr(result, "draws"); this file
# turns them into bundle tables (contracts/schema/):
#   players, markets       who and what
#   prop_projections       mean, median, the engine's line and 21 quantiles, over ALL trials
#   prop_line_probs        P(over) and P(push) at the engine's line and at every quoted
#                          line, over ALL trials
#   sim_samples            the kept trials: the score and every player's numbers
#   venues, odds_snapshots each quote of the run's prop cache, one row per side
# The props model is unvalidated (docs/EVIDENCE_LEDGER.md), and these tables say so through
# dist_params$status. The first trials are a sample like any other: draws are exchangeable.
#
# The weekly workflow uploads its bundle as a public artifact, so sportsbook prices, and the
# chances at the books' own lines, are written only outside CI (the repository rule: raw
# sportsbook payloads are never published).
# Needs R/odds/snapshots.R (the market and venue catalogs).
# =============================================================================

BS_BOX_TRIALS <- 400L
BS_QUANTILES <- seq(0, 1, 0.05)
BS_YES_NO <- "anytime_td"
BS_VENUES <- c(draftkings = "DraftKings", fanduel = "FanDuel", betmgm = "BetMGM", caesars = "Caesars", betrivers = "BetRivers",
               espn_bet = "ESPN BET", kalshi = "Kalshi", smarkets = "Smarkets", pinnacle = "Pinnacle")

#' One player's market in one game: what the kept trials gave him, and his chances over all trials
bs_draw_entry <- function(player_id, player, position, team, market_id, sim_values, box_trials, line, quoted_lines = numeric()) {
  sim_values <- as.numeric(sim_values)
  lines <- sort(unique(c(line, quoted_lines)))
  lines <- lines[is.finite(lines)]
  list(
    player_id = player_id, player = player, position = position, team = team, market_id = market_id,
    line = if (length(line) == 1 && is.finite(line)) line else NA_real_,
    mean = mean(sim_values), median = stats::median(sim_values),
    quantiles = stats::quantile(sim_values, BS_QUANTILES, names = FALSE, type = 1),
    lines = data.frame(line = lines,
                       p_over = vapply(lines, function(l) mean(sim_values > l), 0),
                       p_push = vapply(lines, function(l) mean(sim_values == l), 0)),
    trials = sim_values[seq_len(min(box_trials, length(sim_values)))]
  )
}

#' Prices may enter a bundle only outside CI, whose artifacts are public
bs_quotes_allowed <- function(ci = Sys.getenv("CI")) !nzchar(ci)

bs_venue_id <- function(book) gsub("[^a-z0-9]+", "_", tolower(trimws(as.character(book))))

#' One row per side of each quote, with the capture time both sides share. A price that is not an
#' American price (including a Kalshi quote with no American equivalent) is left out.
bs_quote_rows <- function(quotes, game_ids, player_ids) {
  if (is.null(quotes) || !nrow(quotes)) return(NULL)
  q <- quotes[quotes$game_id %in% game_ids & quotes$player_id %in% player_ids & !is.na(quotes$captured_at) & !is.na(quotes$book), , drop = FALSE]
  if (!nrow(q)) return(NULL)
  col <- function(name) if (name %in% names(q)) suppressWarnings(as.numeric(q[[name]])) else rep(NA_real_, nrow(q))
  yes_no <- q$prop_type %in% BS_YES_NO
  side <- function(name, line, price) {
    data.frame(game_id = q$game_id, market_id = q$prop_type, venue_id = bs_venue_id(q$book), book = trimws(as.character(q$book)), player_id = q$player_id, side = name,
               line = ifelse(is.na(line), col("line"), line), price = price, captured_at = bw_utc(q$captured_at), stringsAsFactors = FALSE)
  }
  out <- rbind(side(ifelse(yes_no, "yes", "over"), col("line_over"), col("over_odds")),
               side(ifelse(yes_no, "no", "under"), col("line_under"), col("under_odds")))
  ok <- is.finite(out$price) & abs(out$price) >= 100 & is.finite(out$line)
  out <- out[ok, , drop = FALSE]
  out$price_american <- as.integer(round(out$price))
  out$price <- NULL
  unique(out)
}

#' The books in a set of quote rows, by the catalog's name or else the feed's own
bs_venues <- function(quotes) {
  first <- quotes[!duplicated(quotes$venue_id), c("venue_id", "book")]
  first <- first[order(first$venue_id), ]
  named <- unname(BS_VENUES[first$venue_id])
  data.frame(venue_id = first$venue_id, display_name = ifelse(is.na(named), first$book, named),
             kind = ifelse(first$venue_id %in% c("kalshi", "smarkets"), "exchange", "sportsbook"), stringsAsFactors = FALSE)
}

#' The optional weekly tables for a props result, or an empty list when it kept no draws
bs_tables <- function(props, sims, include_quotes = bs_quotes_allowed(), game_ids = names(sims)) {
  draws <- attr(props, "draws")
  draws <- draws[names(draws) %in% game_ids]   # a game the bundle does not list has no row to point to
  if (is.null(draws) || !length(draws)) return(list())
  flat <- unlist(lapply(names(draws), function(id) lapply(draws[[id]], function(e) c(list(game_id = id), e))), recursive = FALSE)
  if (!length(flat)) return(list())
  pick <- function(field) vapply(flat, function(e) as.character(e[[field]]), "")
  key <- data.frame(game_id = pick("game_id"), player_id = pick("player_id"), market_id = pick("market_id"), stringsAsFactors = FALSE)

  players <- unique(data.frame(player_id = key$player_id, full_name = pick("player"), position = pick("position"), stringsAsFactors = FALSE))
  catalog <- odds_markets_catalog()
  projections <- key
  projections$dist_family <- "empirical"
  projections$dist_params <- lapply(flat, function(e) list(
    team_id = e$team, status = "unvalidated", line = if (is.na(e$line)) NULL else e$line,
    mean = round(e$mean, 3), median = round(e$median, 3), quantiles = round(e$quantiles, 2)
  ))
  chances <- do.call(rbind, lapply(flat, function(e) {
    at <- if (isTRUE(include_quotes)) e$lines else e$lines[e$lines$line %in% e$line, , drop = FALSE]
    if (nrow(at)) data.frame(player_id = e$player_id, market_id = e$market_id, line = at$line, p_over = at$p_over, p_push = at$p_push,
                             stringsAsFactors = FALSE)
  }))
  chances <- chances[!duplicated(chances[, c("player_id", "market_id", "line")]), , drop = FALSE]

  samples <- do.call(rbind, lapply(names(draws), function(id) {
    entries <- draws[[id]]
    n <- min(vapply(entries, function(e) length(e$trials), 0L))
    s <- data.frame(game_id = id, sim_no = seq_len(n), home_score = as.integer(sims[[id]]$home[seq_len(n)]),
                    away_score = as.integer(sims[[id]]$away[seq_len(n)]), stringsAsFactors = FALSE)
    ids <- vapply(entries, `[[`, "", "player_id")
    s$stats <- lapply(seq_len(n), function(k) {
      by_player <- split(entries, factor(ids, unique(ids)))
      lapply(by_player, function(es) stats::setNames(lapply(es, function(e) round(e$trials[k])), vapply(es, `[[`, "", "market_id")))
    })
    s
  }))

  out <- list(players = players, markets = catalog[catalog$market_id %in% key$market_id, , drop = FALSE],
              prop_projections = projections, prop_line_probs = chances, sim_samples = samples)
  quotes <- if (isTRUE(include_quotes)) bs_quote_rows(attr(props, "quotes"), names(draws), key$player_id) else NULL
  if (!is.null(quotes) && nrow(quotes)) {
    out$venues <- bs_venues(quotes)
    out$odds_snapshots <- unique(quotes[quotes$market_id %in% out$markets$market_id, setdiff(names(quotes), "book"), drop = FALSE])
  }
  out
}
