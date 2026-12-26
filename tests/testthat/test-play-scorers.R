# nfl_play_scorers_v1 (reports/2026-12-26/play-scorers-v1/PROTOCOL.md): the registration matches the written limits, the
# sealed season stays out, and the script will not run the test twice or with other settings.

reg <- jsonlite::read_json(file.path(PROJECT_ROOT, "backtest", "eval_windows", "nfl_play_scorers_v1.json"), simplifyVector = TRUE)

test_that("the scorers protocol matches its recorded sha256 and never reads 2025", {
  expect_identical(digest::digest(gsub("\r\n", "\n", paste0(paste(readLines(file.path(PROJECT_ROOT, reg$protocol_path)), collapse = "\n"), "\n")), algo = "sha256", serialize = FALSE), reg$protocol_sha256)
  used <- unlist(lapply(reg$windows, function(w) c(w$build, w$season)))
  expect_false(any(used %in% reg$never_read))
  expect_true(all(vapply(reg$windows, function(w) max(w$build) < w$season, logical(1))))
})

test_that("the test stage refuses a second run and any other number of games", {
  run <- function(out, n) suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--no-init-file", "backtest/play/run_scorers.R", tempdir(), "test", out, n), stdout = TRUE, stderr = TRUE))
  old <- setwd(PROJECT_ROOT); on.exit(setwd(old))
  done <- file.path(tempdir(), "scorers_done"); dir.create(done, showWarnings = FALSE)
  file.create(file.path(done, "result_2024.json"))
  expect_match(paste(run(done, ""), collapse = " "), "The test runs once", fixed = TRUE)
  expect_match(paste(run(file.path(tempdir(), "scorers_new"), "50"), collapse = " "), "only from a clean commit|protocol's number of games")
})
