if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
  read_month_replicates <- getFromNamespace("read_month_replicates", "benchmarkaudit")
  month_replicate_report <- getFromNamespace("month_replicate_report", "benchmarkaudit")
}

test_month_replicates <- function() {
  county_path <- tempfile(fileext = "-counties.csv")
  state_path <- tempfile(fileext = "-states.csv")
  on.exit(unlink(c(county_path, state_path)))
  county_header <- c(" Period ", "statefp", "GEOID", "INDICATOR", "UNIVERSE", " ESTIMATE ", "MOE",
                     paste0(" Var_Rep", seq_len(80L), " "))
  state_order <- c(seq_len(7L), 8L + rev(seq_len(79L)), 8L)
  signs <- rep(c(-1, 1), each = 40L)
  county_one <- c("2026/02/28", " 01 ", "0500000US01001", "Below threshold", "People",
                  '"1,250"', 33, 1250 + 10 * signs)
  county_two <- c("2026-02-28", "01", "0500000US01003", "Below threshold", "People",
                  250.5, 16, 250.5 + 5 * signs)
  county_other <- c("2026-02-28", "01", "0500000US01001", "Total", "People",
                    3000, 66, 3000 + 20 * signs)
  state_same <- c("02/28/2026", "01", "0400000US01", "Below threshold", "People",
                  '"1,500.5"', 49, 1500.5 + 15 * signs)
  state_other <- c("02/28/2026", "01", "0400000US01", "Total", "People",
                   3010, 46, 3010 + 14 * signs)
  csv_line <- function(values) paste(values, collapse = ",")
  write_inputs <- function(counties = list(county_one, county_two, county_other),
                           states = list(state_other, state_same), headers = county_header) {
    writeLines(enc2utf8(c(paste0("\ufeff", csv_line(headers)), "",
                          vapply(counties, csv_line, character(1)))), county_path, useBytes = TRUE)
    writeLines(c(csv_line(county_header[state_order]),
                 vapply(states, function(row) csv_line(row[state_order]), character(1))), state_path)
  }
  report <- function() month_replicate_report(read_month_replicates(county_path, state_path))
  expect_error <- function(path, line, column, detail) {
    error <- tryCatch(report(), error = identity)
    stopifnot(inherits(error, "error"))
    message <- chartr("\\", "/", conditionMessage(error))
    location <- paste0(chartr("\\", "/", path), ", line ", line)
    for (fragment in c(location, column, detail)) {
      if (!grepl(fragment, message, fixed = TRUE)) stop("Expected ", fragment, " in: ", message)
    }
  }

  write_inputs()
  input <- read_month_replicates(county_path, state_path)
  result <- month_replicate_report(input)
  # The deviations within each group have equal magnitude d, so the variance
  # is (4/80) * 80 * d^2 and the margin reduces to 1.645 * 2 * d.
  # For the first group the largest gap is 10 + (20 - 14) = 16.
  stopifnot(
    identical(input$county$data$GEOID, c("0500000US01001", "0500000US01003", "0500000US01001")),
    identical(result$PERIOD, rep("02/28/2026", 2L)),
    identical(result$STATEFP, rep("01", 2L)),
    identical(result$GEOID, rep("0400000US01", 2L)),
    identical(result$INDICATOR, c("Total", "Below threshold")),
    identical(result[["County sum"]], c(3000, 1500.5)),
    identical(result[["State estimate"]], c(3010, 1500.5)),
    isTRUE(all.equal(result[["County design margin"]], 2 * 1.645 * c(20, 15))),
    isTRUE(all.equal(result[["State design margin"]], 2 * 1.645 * c(14, 15))),
    identical(result[["Published state margin"]], c(46, 49)),
    identical(result[["Estimate gap"]], c(10, 0)),
    identical(result[["Largest replicate gap"]], c(16, 0)),
    identical(result[["Design finding"]], c("Check differences before choosing a source.",
                                            "Use published state estimate. Combining adds no precision."))
  )

  # A single different replicate with the same point estimate and nearly
  # identical margins still requires a source check.
  changed_replicate <- state_same
  changed_replicate[87L] <- "1516.5"
  write_inputs(states = list(state_other, changed_replicate))
  result <- report()
  stopifnot(result[["Estimate gap"]][2L] == 0, result[["Largest replicate gap"]][2L] == 1,
            result[["Design finding"]][2L] == "Check differences before choosing a source.")
  bad_margin <- state_same
  bad_margin[7L] <- "45"
  write_inputs(states = list(state_other, bad_margin))
  stopifnot(report()[["Design finding"]][2L] == "Check the published state margin against the state replicates.")

  zero_estimate <- state_other
  zero_estimate[6L] <- "0"
  write_inputs(states = list(zero_estimate, state_same))
  stopifnot(report()[["Design finding"]][1L] == "Check the survey guidance for zero estimates.")
  zero_design <- state_other
  zero_design[-seq_len(7L)] <- zero_design[6L]
  write_inputs(states = list(zero_design, state_same))
  stopifnot(report()[["Design finding"]][1L] == "Check the zero margin of error.")

  missing_last <- county_header
  missing_last[87L] <- "unrelated"
  write_inputs(headers = missing_last)
  expect_error(county_path, 1, "VAR_REP80", "add a VAR_REP80 column")
  duplicate_last <- county_header
  duplicate_last[87L] <- "VAR_REP79"
  write_inputs(headers = duplicate_last)
  expect_error(county_path, 1, "VAR_REP79", "keep one VAR_REP79 column")
  invalid_replicate <- county_two
  invalid_replicate[18L] <- '"12,50"'
  write_inputs(counties = list(county_one, invalid_replicate, county_other))
  expect_error(county_path, 4, "VAR_REP11", "Use groups of three")

  # A missing leading zero belongs to the STATEFP column.
  unpadded_county <- county_one
  unpadded_county[2L] <- "1"
  unpadded_state <- state_same
  unpadded_state[2L] <- "1"
  write_inputs(counties = list(unpadded_county, county_two, county_other),
               states = list(state_other, unpadded_state))
  expect_error(county_path, 3, "column 'STATEFP'", "STATEFP must be two digits, e.g. 01")

  # A county GEOID must belong to the state identified by the group key.
  foreign_county <- county_two
  foreign_county[3L] <- "0500000US56001"
  write_inputs(counties = list(county_one, foreign_county, county_other))
  expect_error(county_path, 4, "GEOID", "state code 56 does not match STATEFP 01")
  legacy_county <- county_one
  legacy_county[3L] <- "05000US01001"
  county_fips <- county_two
  county_fips[3L] <- "01003"
  fips_header <- county_header
  fips_header[3L] <- "county_fips"
  write_inputs(counties = list(legacy_county, county_fips, county_other), headers = fips_header)
  stopifnot(identical(report(), month_replicate_report(input)))
  county_fips[3L] <- "56001"
  write_inputs(counties = list(legacy_county, county_fips, county_other), headers = fips_header)
  expect_error(county_path, 4, "county_fips", "state code 56 does not match STATEFP 01")

  write_inputs(counties = list(county_one, county_one, county_other))
  expect_error(county_path, 4, "GEOID", "duplicate county key")
  write_inputs(states = list(state_same, state_same))
  expect_error(state_path, 3, "PERIOD", "duplicate state group")
  write_inputs(states = list(state_same))
  expect_error(county_path, 5, "PERIOD", "no matching state group")
  write_inputs(counties = list(county_one, county_two))
  expect_error(state_path, 2, "PERIOD", "no matching counties")

  write_inputs()
  path <- tempfile()
  dir.create(path)
  on.exit(unlink(path, recursive = TRUE), add = TRUE)
  design <- file.path(path, "design.csv")
  design_md <- file.path(path, "design.md")
  choices <- file.path(path, "choices.csv")
  release <- file.path(path, "release.md")
  archive <- file.path(path, "release.csv")
  run <- function(out, ...) {
    capture.output(audit_month(county_path, state_path, out, replicates = TRUE, ...))
  }
  read_csv <- function(file) {
    utils::read.csv(file, fileEncoding = "UTF-8-BOM", colClasses = "character", check.names = FALSE)
  }
  console <- run(design)
  stopifnot(identical(console[1L],
                      "1 of 2 groups can use the published state estimate with no precision gain. 1 needs design review."),
            identical(chartr("\\", "/", console[2L]), paste("Wrote", chartr("\\", "/", design))))
  data <- read_csv(design)
  stopifnot(identical(data$GEOID, rep("0400000US01", 2L)),
            as.numeric(data[["Largest replicate gap (people)"]][1L]) == 16,
            abs(as.numeric(data[["County design margin (people)"]][2L]) - 49.35) < 1e-10)
  invisible(run(design_md))
  md <- readLines(design_md, encoding = "UTF-8")
  contains <- function(lines, fragment) any(grepl(fragment, lines, fixed = TRUE))
  stopifnot(contains(md, "variance factor of 4/80"),
            contains(md, "1,500.5 +/- 49.35"),
            contains(md, "Use published state estimate. Combining adds no precision."))
  names_path <- file.path(path, "state-names.csv")
  writeLines(c("State FIPS,State Name", "01,Alabama"), names_path)
  invisible(run(design_md, title = "Replicate review #2", state_names = names_path))
  named_md <- readLines(design_md, encoding = "UTF-8")
  stopifnot(named_md[1L] == "# Replicate review \\#2",
            contains(named_md, "State names come from state-names.csv."),
            contains(named_md, "| Alabama (01) | 0400000US01 |"),
            contains(named_md, "1,500.5 +/- 49.35"),
            identical(md[startsWith(md, "|")][1:2], named_md[startsWith(named_md, "|")][1:2]))

  console <- run(choices, review = design)
  stopifnot(console[1L] == "2 groups need a source choice. 1 has an open design check.")
  sheet <- read_csv(choices)
  entry_fields <- c("source", "Reviewer", "Confirmed on", "Input version")
  stopifnot(identical(sheet[["Next step"]], c("Check differences before choosing a source.",
                                             "Confirm the published state source.")),
            "replicate choice sheet includes blank signoff fields" =
              all(entry_fields %in% names(sheet)) && all(unlist(sheet[entry_fields]) == ""),
            all(vapply(sheet[setdiff(names(sheet), entry_fields)],
                       function(values) any(nzchar(values)), logical(1))),
            contains(sheet$Evidence, "all 80 replicates"))
  stopifnot(run(release, sources = choices, signoff = TRUE)[1L] ==
              "0 of 2 groups ready to publish. 2 need review.")
  sheet$source <- c("", "published state")
  sheet[["Reviewer"]] <- c("", "Example reviewer")
  sheet[["Confirmed on"]] <- c("", "2026-02-28")
  sheet[["Input version"]] <- c("", "Example version 1")
  evidence_with_note <- paste(sheet$Evidence[2L], "Also checked against last month.")
  sheet$Evidence[2L] <- evidence_with_note
  utils::write.csv(sheet, choices, row.names = FALSE)
  console <- run(release, sources = choices, signoff = TRUE, title = "Example poverty brief")
  md <- readLines(release, encoding = "UTF-8")
  stopifnot(console[1L] == "1 of 2 groups ready to publish. 1 need review.",
            md[1L] == "# Example poverty brief",
            contains(md, "0400000US01"),
            contains(md, "Published state | 1,500.5 | Margin +/- 49"),
            contains(md, "Combining adds no precision."),
            contains(md, "Check differences before choosing a source."),
            !contains(md, "MD5"))
  invisible(run(archive, sources = choices, signoff = TRUE))
  archived <- read_csv(archive)
  stopifnot("Reviewed inputs (MD5)" %in% names(archived),
            all(vapply(archived, function(values) any(nzchar(values)), logical(1))),
            "Signed release keeps the supplied evidence and appended note once" =
              identical(archived$Evidence[2L], evidence_with_note) &&
              any(endsWith(md, paste0(" | ", evidence_with_note, " |"))))

  sheet$source[2L] <- "model"
  utils::write.csv(sheet, choices, row.names = FALSE)
  error <- tryCatch(run(release, sources = choices, signoff = TRUE), error = conditionMessage)
  stopifnot(contains(error, "choose published state or leave it blank for a replicate review"))

  changed <- data
  changed[["Largest replicate gap (people)"]][1L] <- "15"
  utils::write.csv(changed, design, row.names = FALSE)
  error <- tryCatch(run(choices, review = design), error = conditionMessage)
  stopifnot(contains(error, "Largest replicate gap (people)"),
            contains(error, "review differs from the current inputs"))

  decimal_county <- county_other
  decimal_county[6L] <- "30000.4"
  decimal_county[-seq_len(7L)] <- as.character(30000 + 20 * signs)
  decimal_county[87L] <- "30020.4"
  decimal_state <- state_other
  decimal_state[6L:7L] <- c("30000", "66")
  decimal_state[-seq_len(7L)] <- as.character(30000 + 20 * signs)
  small_gap_state <- state_same
  small_gap_state[6L] <- "1500.50000001"
  write_inputs(counties = list(county_one, county_two, decimal_county),
               states = list(decimal_state, small_gap_state))
  invisible(run(design))
  data <- read_csv(design)
  gap_columns <- c("Estimate gap", "Largest replicate gap")
  gap_csv_columns <- paste0(gap_columns, " (people)")
  stopifnot("replicate CSV gaps omit floating-point noise" =
              all(unlist(data[1L, gap_csv_columns]) == "0.4"),
            "small replicate CSV gaps remain visible" = as.numeric(data[[gap_csv_columns[1L]]][2L]) > 0,
            "replicate precision does not change findings" =
              all(data[["Design finding"]] == "Check differences before choosing a source."))
  new_choices <- run(choices, review = design)[1L]
  pending_sheet <- read_csv(choices)
  stopifnot(all(c(entry_fields, "Evidence") %in% names(pending_sheet)),
            all(unlist(pending_sheet[c(entry_fields, "Evidence")]) == ""))
  current <- report()
  for (i in seq_along(gap_columns)) {
    data[[gap_csv_columns[i]]] <- formatC(current[[gap_columns[i]]], width = 1L,
                                         digits = 15L, format = "g", decimal.mark = ".")
  }
  utils::write.csv(data, design, row.names = FALSE)
  stopifnot("full-precision replicate reviews still open" = identical(run(choices, review = design)[1L], new_choices))
}

test_month_replicates()
cat("PASS monthly replicate design margins, CSV input errors, source choices and signoff\n")
