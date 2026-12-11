if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

check_month_selection <- function() {
  folder <- tempfile()
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE))
  counties <- file.path(folder, "counties.csv")
  states <- file.path(folder, "states.csv")
  review <- file.path(folder, "review.csv")
  choices <- file.path(folder, "choices.csv")
  choice_md <- file.path(folder, "choices.md")
  release <- file.path(folder, "release.csv")
  release_md <- file.path(folder, "release.md")

  header <- " period , STATEFP ,geoid,Indicator,UNIVERSE,Estimate_n, MOE90_N "
  state_header <- paste(header, "COUNTY_CALIBRATED,COUNTY_ERROR_ASSUMPTION,COUNTY_ERROR_BASIS,RADIUS,RADIUS_BASIS",
                        sep = ",")
  state_rows <- c("2024-12,48,48000,Uninsured,Under 65,2000,100,yes,unknown,,1,",
                  '11/30/2024,04,04000,Caf\u00e9 | health,Under 65,"2,100",100,no,uncorrelated,Separate samples,0.2,Design memo',
                  "2024-11,04,04000,Uninsured,Near poverty,755,40,yes,unknown,,1,")
  write_utf8 <- function(lines, path) writeLines(enc2utf8(lines), path, useBytes = TRUE)
  write_utf8(c(paste0("\ufeff", header), "2024-12,48,48001,Uninsured,Under 65,1100,80",
               "2024-12,48,48003,Uninsured,Under 65,900,60",
               '2024/11/30,04,04001,Caf\u00e9 | health,Under 65,"1,250",60', "",
               "11/30/2024,04,04003,Caf\u00e9 | health,Under 65,750,80",
               "2024-11,04,04001,Uninsured,Near poverty,750,30"), counties)
  write_utf8(c(state_header, state_rows), states)

  read_bytes <- function(path) readBin(path, "raw", n = file.size(path))
  read_csv <- function(path) {
    bytes <- read_bytes(path)
    stopifnot(identical(bytes[1:3], as.raw(c(239L, 187L, 191L))))
    copy <- file.path(folder, "without-bom.csv")
    writeBin(bytes[-(1:3)], copy)
    utils::read.csv(copy, colClasses = "character", check.names = FALSE, encoding = "UTF-8", na.strings = NULL)
  }
  write_csv <- function(table, path) {
    quote_csv <- function(values) paste0('"', gsub('"', '""', values, fixed = TRUE), '"')
    rows <- do.call(paste, c(unname(lapply(table, quote_csv)), sep = ","))
    write_utf8(c(paste0("\ufeff", paste(quote_csv(names(table)), collapse = ",")), rows), path)
  }
  slashes <- function(path) chartr("\\", "/", path)
  expect_error <- function(expr, path, line, column, fix, output) {
    before <- read_bytes(output)
    error <- tryCatch(force(expr), error = identity)
    stopifnot(inherits(error, "error"))
    for (part in c(paste0(slashes(path), ", line ", line), column, fix)) {
      if (!grepl(part, slashes(conditionMessage(error)), fixed = TRUE)) {
        stop("Expected ", sQuote(part), " in error: ", conditionMessage(error))
      }
    }
    stopifnot(identical(read_bytes(output), before))
  }

  invisible(capture.output(audit_month(counties, states, review)))
  console <- capture.output(audit_month(counties, states, choices, review = review))
  stopifnot(identical(console[1L], "3 groups need a source choice. 2 have open model checks."),
            length(console) == 2L, slashes(console[2L]) == paste0("Wrote ", slashes(choices)))
  table <- read_csv(choices)
  editable <- c("source", "Evidence", "Reviewer", "Confirmed on", "Input version")
  fingerprint <- "Reviewed inputs (MD5)"
  checksums <- unname(tools::md5sum(c(counties, states)))
  model_columns <- c("Model people", "Model 95% lower (people)", "Model 95% upper (people)")
  stopifnot(identical(names(table), c("Release period", "State FIPS", "Measure", "Population",
                                      "Published people", "State 90% margin (people)", model_columns,
                                      "Overlap radius", "Next step", editable, fingerprint)),
            identical(table[["Release period"]], c("2024-12", "11/30/2024", "2024-11")),
            identical(table[["State FIPS"]], c("48", "04", "04")),
            table$Measure[2L] == "Caf\u00e9 | health", table$Population[3L] == "Near poverty",
            identical(as.numeric(table[["Published people"]]), c(2000, 2100, 755)),
            identical(as.numeric(table[["State 90% margin (people)"]]), c(100, 100, 40)),
            all(table[c(1L, 3L), c(model_columns, "Overlap radius")] == ""),
            table[["Overlap radius"]][2L] == "0.2", all(table[editable] == ""),
            identical(which(nzchar(table[[fingerprint]])), 1L),
            all(vapply(checksums, grepl, logical(1), x = table[[fingerprint]][1L], fixed = TRUE)),
            grepl("calibrated county estimates", table[["Next step"]][1L], fixed = TRUE),
            table[["Next step"]][2L] == "Choose a source.")

  # Independent check. The 60/80 margins combine to the state margin of 100.
  # Equal weighting at the upper correlation bound 0.2 gives variance 0.6
  # times the variance of either input and a center halfway between the totals.
  half_width <- 1.95996398 * sqrt(0.6) * 100 / 1.64485363
  expected <- c(2050, floor(2050 - half_width), ceiling(2050 + half_width))
  stopifnot(identical(as.numeric(table[2L, model_columns]), expected))

  invisible(capture.output(audit_month(counties, states, choice_md, review = review)))
  choice_lines <- readLines(choice_md, encoding = "UTF-8")
  choice_rows <- choice_lines[startsWith(choice_lines, "|")]
  stopifnot(length(choice_rows) == 5L, any(grepl("90%", choice_lines, fixed = TRUE)),
            any(grepl("95%", choice_lines, fixed = TRUE)),
            any(grepl("| 04 | Caf\u00e9 \\| health |", choice_rows, fixed = TRUE)))

  original_choices <- read_bytes(choices)
  supplied_review <- read_csv(review)
  supplied_review$PERIOD[2L] <- "2024-11-30"
  write_csv(supplied_review[3:1, ], review)
  locale <- Sys.getlocale("LC_CTYPE")
  Sys.setlocale("LC_CTYPE", "C")
  tryCatch({
    invisible(capture.output(audit_month(counties, states, choices, review = review)))
    stopifnot(identical(read_bytes(choices), original_choices))
  }, finally = Sys.setlocale("LC_CTYPE", locale))

  # Changing a candidate after review requires a new review before handoff.
  changed_rows <- state_rows
  changed_rows[2L] <- sub('"2,100"', '"2,105"', changed_rows[2L], fixed = TRUE)
  write_utf8(c(state_header, changed_rows), states)
  expect_error(audit_month(counties, states, choices, review = review), review, 3,
               "column", "Run the monthly review again", choices)
  write_utf8(c(state_header, state_rows), states)

  # A signed release keeps its full header even when every choice is pending.
  invisible(capture.output(audit_month(counties, states, release, sources = choices, signoff = TRUE)))
  pending <- read_csv(release)

  # The sheet becomes a legacy source file by filling in its `source` column.
  table$source[1:2] <- c(" Published state ", " MODEL ")
  write_csv(table[c(2L, 3L, 1L), ], choices)
  console <- capture.output(audit_month(counties, states, release, sources = choices))
  stopifnot(console[1L] == "2 of 3 groups ready to publish. 1 need review.")
  unsigned <- read_csv(release)
  stopifnot(identical(unsigned$Source, c("Published state", "Model: weighted total", "")),
            identical(unsigned[["State FIPS"]], c("48", "04", "04")),
            !any(editable[3:5] %in% names(unsigned)))
  signed_columns <- c(names(unsigned), editable[3:5], fingerprint)
  stopifnot(signed_release_header_stays_fixed = identical(names(pending), signed_columns),
            all(pending[c("Source", "People", "Evidence", editable[3:5])] == ""))

  table$Evidence[1:2] <- c("Calibration note S1", 'Caf\u00e9 memo, "table 2"')
  table$Reviewer[1:2] <- "Reviewer A"
  table[["Confirmed on"]][1:2] <- c("1/18/2025", "2025/01/18")
  table[["Input version"]][1:2] <- "Synthetic 2025-01 v2"
  fixes <- c("Reviewer" = "enter the reviewer name or ID", "Input version" = "enter the version",
             "Evidence" = "enter the evidence", "Confirmed on" = "enter the confirmation date")
  for (column in names(fixes)) {
    incomplete <- table
    incomplete[[column]][1L] <- ""
    write_csv(incomplete, choices)
    expect_error(audit_month(counties, states, release, sources = choices, signoff = TRUE),
                 choices, 2, column, fixes[[column]], release)
  }
  invalid_date <- table
  invalid_date[["Confirmed on"]][2L] <- "2025-02-30"
  write_csv(invalid_date, choices)
  expect_error(audit_month(counties, states, release, sources = choices, signoff = TRUE),
               choices, 3, "Confirmed on", "enter a valid date", release)

  # Sorting the worksheet keeps the stamp with its original row.
  write_csv(table[c(2L, 3L, 1L), ], choices)
  Sys.setlocale("LC_CTYPE", "C")
  tryCatch(invisible(capture.output(audit_month(counties, states, release, sources = choices, signoff = TRUE))),
           finally = Sys.setlocale("LC_CTYPE", locale))
  signed <- read_csv(release)
  stopifnot(identical(names(signed), signed_columns), identical(signed$Source, unsigned$Source),
            identical(signed[["Release status"]], unsigned[["Release status"]]),
            identical(signed$Evidence, table$Evidence), identical(signed$Reviewer, table$Reviewer),
            identical(signed[["Confirmed on"]], c("2025-01-18", "2025-01-18", "")),
            identical(signed[["Input version"]], table[["Input version"]]),
            identical(signed[[fingerprint]], table[[fingerprint]]),
            identical(as.numeric(signed[2L, c("People", "Interval lower (people)", "Interval upper (people)")]),
                      expected))

  # Even a byte change that leaves every candidate unchanged requires new signoff.
  original_counties <- read_bytes(counties)
  cat("\n", file = counties, append = TRUE)
  expect_error(audit_month(counties, states, release, sources = choices, signoff = TRUE),
               choices, 4, fingerprint, "regenerate the source choices", release)
  writeBin(original_counties, counties)

  invisible(capture.output(audit_month(counties, states, release_md, sources = choices, signoff = TRUE)))
  signed_lines <- readLines(release_md, encoding = "UTF-8")
  stopifnot(all(c("Reviewer for ready rows is Reviewer A.", "Confirmation date for ready rows is 2025-01-18.",
                  "Input version for ready rows is Synthetic 2025-01 v2.") %in% signed_lines),
            !any(grepl("| Reviewer |", signed_lines, fixed = TRUE)),
            any(grepl(unname(tools::md5sum(counties)), signed_lines, fixed = TRUE)),
            any(grepl(unname(tools::md5sum(states)), signed_lines, fixed = TRUE)))
  table$Reviewer[2L] <- "Reviewer B"
  write_csv(table[c(names(table)[1:4], editable)], choices)
  invisible(capture.output(audit_month(counties, states, release_md, sources = choices, signoff = TRUE)))
  signed_lines <- readLines(release_md, encoding = "UTF-8")
  stopifnot(any(grepl("| Reviewer |", signed_lines, fixed = TRUE)),
            any(grepl("| Reviewer B |", signed_lines, fixed = TRUE)),
            !any(startsWith(signed_lines, "Reviewer for ready rows")))

  # A fully calibrated batch has no selectable model values or radius column.
  calibrated <- state_rows
  calibrated[2L] <- sub("no,uncorrelated,Separate samples,0.2,Design memo", "yes,unknown,,1,",
                        calibrated[2L], fixed = TRUE)
  write_utf8(c(state_header, calibrated), states)
  invisible(capture.output(audit_month(counties, states, review)))
  invisible(capture.output(audit_month(counties, states, choices, review = review)))
  no_model <- read_csv(choices)
  stopifnot(!any(c(model_columns, "Overlap radius") %in% names(no_model)),
            all(editable %in% names(no_model)), nrow(no_model) == 3L)
}

check_month_selection()
cat("PASS monthly choices and signed release roundtrip with an independently calculated model interval\n")
