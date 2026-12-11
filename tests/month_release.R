if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

check_month_release <- function() {
  folder <- tempfile()
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE))
  counties <- file.path(folder, "counties.csv")
  states <- file.path(folder, "states.csv")
  sources <- file.path(folder, "sources.csv")
  csv <- file.path(folder, "release.csv")
  markdown <- file.path(folder, "release.md")
  header <- " Release_Month ,STATE_FIPS,county_fips,Measure,population, COUNT_PEOPLE ,margin90_people"
  county_rows <- c('2026-11-30,01,01001,Caf\u00e9 | care,Under 65,"1,250",30',
                   "2026/11/30,01,01003,Caf\u00e9 | care,Under 65,750,40", "",
                   "2026-11,01,01001,Uninsured,Under 65,1950,100",
                   "2026-10,01,01001,Uninsured,Under 65,1700,100",
                   "2026-11-30,01,01001,Caf\u00e9 | care,All ages,2500,70")
  writeLines(enc2utf8(c(paste0("\ufeff", header), county_rows)), counties, useBytes = TRUE)
  state_header <- paste(sub("county_fips", "state_geoid", header),
                        "county_calibrated,county_error_assumption,county_error_basis,radius,radius_basis",
                        sep = ",")
  state_rows <- c('2026-11,01,01000,Uninsured,Under 65,"1,950.5",100.5,yes,unknown,,1,',
                  "11/30/2026,01,01000,Caf\u00e9 | care,Under 65,2020,50,no,uncorrelated,Separate samples,0.6,Design memo",
                  "2026-10,01,01000,Uninsured,Under 65,1700,100,yes,unknown,,1,",
                  "2026-11-30,01,01000,Caf\u00e9 | care,All ages,2510,75,no,uncorrelated,Separate samples,1,")
  writeLines(enc2utf8(c(state_header, state_rows)), states, useBytes = TRUE)
  source_header <- " release_month , State_FIPS , measure,population, SOURCE "
  decisions <- c("2026/11/30,01,Cafe\u0301 | care,Under 65, MODEL ", "",
                 "2026-11,01,Uninsured,Under 65,Published state",
                 "2026-10,01,Uninsured,Under 65,")
  write_sources <- function(rows = decisions, header = source_header) {
    writeLines(enc2utf8(c(paste0("\ufeff", header), rows)), sources, useBytes = TRUE)
  }
  write_sources()
  bom <- as.raw(c(239L, 187L, 191L))
  read_release <- function(path) {
    connection <- file(path, "rb")
    on.exit(close(connection))
    stopifnot(identical(readBin(connection, "raw", 3L), bom))
    lines <- readLines(connection, encoding = "UTF-8")
    utils::read.csv(text = lines, colClasses = "character", check.names = FALSE, encoding = "UTF-8")
  }
  read_bytes <- function(path) readBin(path, "raw", n = file.size(path))
  normalize_slashes <- function(path) chartr("\\", "/", path)
  review_path <- file.path(folder, "review.csv")
  invisible(capture.output(audit_month(counties, states, review_path)))
  review <- read_release(review_path)
  open_checks <- review[["Checks to complete"]][3L]
  stopifnot(review[["Review status"]][1L] == "Review needed",
            review[["Review status"]][2L] == "No open assumption checks",
            grepl("Check the county error covariance.", open_checks, fixed = TRUE),
            review[["Checks to complete"]][4L] == "")
  console <- capture.output(audit_month(counties, states, csv, sources = sources))
  stopifnot(console[1L] == "2 of 4 groups ready to publish. 2 need review.",
            normalize_slashes(console[2L]) == paste0("Wrote ", normalize_slashes(csv)))
  report <- read_release(csv)
  stopifnot(identical(names(report), c("Release period", "State FIPS", "State GEOID", "Measure",
                                      "Population", "Release status", "Source", "People",
                                      "Margin of error (people)", "Interval lower (people)",
                                      "Interval upper (people)", "Confidence (%)", "Overlap radius",
                                      "Next step", "Evidence")),
            identical(report[["Release period"]], c("2026-11", "11/30/2026", "2026-10", "2026-11-30")),
            identical(report[["State FIPS"]], rep("01", 4L)),
            identical(report[["State GEOID"]], rep("01000", 4L)),
            report$Measure[2L] == "Caf\u00e9 | care", report$Population[4L] == "All ages",
            identical(report[["Release status"]], rep(c("Ready to publish", "Needs review"), each = 2L)),
            identical(report$Source, c("Published state", "Model: weighted total", "", "")),
            identical(report[["Confidence (%)"]], c("90", "95", "", "")),
            report$People[1L] == "1950.5", report[["Margin of error (people)"]][1L] == "100.5",
            report[["Interval lower (people)"]][1L] == "", report[["Overlap radius"]][1L] == "",
            report[["Margin of error (people)"]][2L] == "", report[["Overlap radius"]][2L] == "0.6",
            all(report[3:4, 7:13] == ""),
            identical(report[["Next step"]], c("", "", open_checks, "Choose a source.")),
            all(report$Evidence == ""))

  # Independent calculation. The 30/40 county margins and the state margin
  # give equal standard errors. Equal weighting at correlation 0.6 has
  # variance (1 + 0.6) / 2 times the state variance and center (2000 + 2020) / 2.
  half_width <- 1.95996 * sqrt(0.8) * 50 / 1.64485
  actual <- as.numeric(report[2L, c("People", "Interval lower (people)", "Interval upper (people)")])
  stopifnot(identical(actual, c(2010, floor(2010 - half_width), ceiling(2010 + half_width))))

  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  table <- rendered[startsWith(rendered, "|")]
  table_header <- paste0("| Release period | State FIPS | Measure | Population | ",
                         "Release status | Source | People | Uncertainty |")
  published_note <- "Published state counts keep their 90% margin of error."
  model_notes <- c("Model results use a 95% interval.",
                   "The model uses 90% input margins and assumes zero covariance between county errors.")
  stopifnot(length(table) == 6L,
            table[1L] == paste(table_header, "Next step |"),
            all(c(published_note, model_notes) %in% rendered),
            any(grepl("counties.csv, states.csv, sources.csv", rendered, fixed = TRUE)),
            any(grepl("Overlap radius for model results: 0.6.", rendered, fixed = TRUE)),
            endsWith(table[5L], paste("Needs review |  |  |  |", open_checks, "|")),
            endsWith(table[6L], "Needs review |  |  |  | Choose a source. |"),
            any(grepl(" | 2,010 | 95% interval", table, fixed = TRUE)),
            any(grepl("Caf\u00e9 \\| care", table, fixed = TRUE)))

  state_names <- file.path(folder, "state-names.csv")
  name_header <- "\ufeff state_fips , state name "
  write_names <- function(rows) {
    writeLines(enc2utf8(c(name_header, rows)), state_names, useBytes = TRUE)
  }
  write_names(c('"01","Caf\u00e9 | West"', "", "02,East"))
  write_custom_release <- function() {
    invisible(capture.output(result <- audit_month(counties, states, markdown, sources = sources,
                                                   state_names = state_names,
                                                   title = " Poverty & care #1 ")))
    result
  }
  expected_release <- write_custom_release()
  expected_markdown <- read_bytes(markdown)
  # Load the mapping helpers before changing locale. The installed package
  # library path itself may contain characters outside the C locale.
  original_locale <- Sys.getlocale("LC_CTYPE")
  Sys.setlocale("LC_CTYPE", "C")
  custom_release <- tryCatch(write_custom_release(), finally = Sys.setlocale("LC_CTYPE", original_locale))
  custom <- readLines(markdown, encoding = "UTF-8")
  stopifnot(identical(custom_release, expected_release), identical(read_bytes(markdown), expected_markdown),
            custom[1L] == "# Poverty &amp; care \\#1",
            sum(custom == "State names come from state-names.csv.") == 1L,
            sum(grepl("| Caf\u00e9 \\| West (01) |", custom, fixed = TRUE)) == 4L,
            identical(custom_release[["State FIPS"]], report[["State FIPS"]]))

  write_names("02,East")
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources,
                                      state_names = state_names)))
  fallback <- readLines(markdown, encoding = "UTF-8")
  stopifnot(fallback[1L] == "# Monthly health release",
            identical(fallback[startsWith(fallback, "|")], table))
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources,
                                      title = "Poverty briefing")))
  title_only <- readLines(markdown, encoding = "UTF-8")
  stopifnot(title_only[1L] == "# Poverty briefing", identical(title_only[-1L], rendered[-1L]))

  write_names(c("01,First", "", "01,Second"))
  error <- tryCatch(audit_month(counties, states, markdown, sources = sources, state_names = state_names),
                    error = identity)
  stopifnot(inherits(error, "error"),
            grepl(paste0(normalize_slashes(state_names), ", line 4, column 'state_fips'"),
                  normalize_slashes(conditionMessage(error)), fixed = TRUE),
            grepl("keep one name per state FIPS key", conditionMessage(error), fixed = TRUE),
            identical(readLines(markdown, encoding = "UTF-8"), title_only))

  error <- tryCatch(audit_month(counties, states, csv, sources = sources, state_names = state_names),
                    error = identity)
  stopifnot(inherits(error, "error"),
            grepl("only for a Markdown review or release", conditionMessage(error), fixed = TRUE),
            identical(read_release(csv), report))
  error <- tryCatch(audit_month(counties, states, markdown, sources = sources, title = "Poverty\nbriefing"),
                    error = identity)
  stopifnot(inherits(error, "error"), grepl("one nonblank line", conditionMessage(error), fixed = TRUE),
            identical(readLines(markdown, encoding = "UTF-8"), title_only))

  write_names("01,West")
  signed_sources <- file.path(folder, "signed-sources.csv")
  writeLines(c(paste0(source_header, ",Evidence,Reviewer,Confirmed on,Input version"),
               "2026-11,01,Uninsured,Under 65,published state,Design review,Reviewer 01,2026-12-01,Synthetic v1"),
             signed_sources)
  invisible(capture.output(audit_month(counties, states, markdown, sources = signed_sources, signoff = TRUE,
                                      state_names = state_names, title = "Signed poverty briefing")))
  signed <- readLines(markdown, encoding = "UTF-8")
  stopifnot(signed[1L] == "# Signed poverty briefing",
            sum(grepl("| West (01) |", signed, fixed = TRUE)) == 4L,
            "Reviewer for ready rows is Reviewer 01." %in% signed)

  evidence_header <- paste0(source_header, ", eViDeNcE ")
  evidence_rows <- decisions
  evidence_rows[1L] <- paste0(evidence_rows[1L], ',"   "')
  evidence_rows[3L] <- paste0(evidence_rows[3L], ',"  Caf\u00e9 memo, ""table 2"" | row 4  "')
  evidence_rows[4L] <- paste0(evidence_rows[4L], ",Design follow-up")
  write_sources(evidence_rows, evidence_header)
  invisible(capture.output(audit_month(counties, states, csv, sources = sources)))
  with_evidence <- read_release(csv)
  stopifnot(identical(with_evidence[names(report) != "Evidence"], report[names(report) != "Evidence"]),
            identical(with_evidence$Evidence, c('Caf\u00e9 memo, "table 2" | row 4', "",
                                               "Design follow-up", "")))
  before <- read_bytes(csv)
  locale <- Sys.getlocale("LC_CTYPE")
  Sys.setlocale("LC_CTYPE", "C")
  tryCatch({
    invisible(capture.output(audit_month(counties, states, csv, sources = sources)))
    stopifnot(identical(read_bytes(csv), before), identical(read_release(csv), with_evidence))
  }, finally = Sys.setlocale("LC_CTYPE", locale))

  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  table <- rendered[startsWith(rendered, "|")]
  stopifnot(table[1L] == paste(table_header, "Next step | Evidence |"),
            endsWith(table[3L], ' |  | Caf\u00e9 memo, "table 2" \\| row 4 |'),
            endsWith(table[5L], paste(open_checks, "| Design follow-up |")),
            endsWith(table[6L], "Choose a source. |  |"))

  expect_error <- function(path, line, column, fix, output = csv) {
    error <- tryCatch(audit_month(counties, states, output, sources = sources), error = identity)
    stopifnot(inherits(error, "error"))
    for (part in c(paste0(normalize_slashes(path), ", line ", line), column, fix)) {
      stopifnot(grepl(part, normalize_slashes(conditionMessage(error)), fixed = TRUE))
    }
    stopifnot(identical(read_bytes(csv), before))
  }
  write_sources(sub("Published state", "state", decisions, fixed = TRUE))
  expect_error(sources, 4, "SOURCE", "published state, model, or leave it blank")
  write_sources(c(decisions, "11/30/2026,01,Caf\u00e9 | care,Under 65,model"))
  expect_error(sources, 6, "measure", "one source row per group")
  write_sources(c(decisions, "2026-11,01,Uninsured,All ages,model"))
  expect_error(sources, 6, "population", "match a group in")
  write_sources(sub("Published state", "model", decisions, fixed = TRUE))
  expect_error(sources, 4, "SOURCE", "resolve the open model checks")
  write_sources(sub("2026/11/30", "2026/11/31", decisions, fixed = TRUE))
  expect_error(sources, 2, "release_month", "enter a valid date")
  write_sources(header = "release_month,state_fips,measure,population,unknown")
  expect_error(sources, 1, "SOURCE", "add a SOURCE column")
  write_sources(header = paste0(source_header, ",source"), rows = paste0(decisions[-2L], ","))
  expect_error(sources, 1, "SOURCE", "keep one SOURCE column")
  write_sources(header = paste0(evidence_header, ", EVIDENCE "), rows = character())
  expect_error(sources, 1, "EVIDENCE", "keep one EVIDENCE column")

  write_sources()
  original_sources <- read_bytes(sources)
  error <- tryCatch(audit_month(counties, states, sources, sources = sources), error = identity)
  stopifnot(inherits(error, "error"), grepl("differs from the input files", conditionMessage(error)),
            identical(read_bytes(sources), original_sources))

  writeLines(enc2utf8(c(state_header, sub("100.5", '"100,5"', state_rows, fixed = TRUE))),
             states, useBytes = TRUE)
  expect_error(states, 2, "margin90_people", "use a decimal point")
  writeLines(enc2utf8(c(state_header, state_rows)), states, useBytes = TRUE)

  write_sources(character())
  console <- capture.output(audit_month(counties, states, csv, sources = sources))
  pending <- read_release(csv)
  stopifnot(console[1L] == "0 of 4 groups ready to publish. 4 need review.",
            identical(names(pending), names(report)), all(pending[["Release status"]] == "Needs review"),
            all(pending[7:13] == ""), all(pending$Evidence == ""),
            identical(pending[["Next step"]], ifelse(nzchar(review[["Checks to complete"]]),
                                                     review[["Checks to complete"]], "Choose a source.")))
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  stopifnot(!any(c(published_note, model_notes) %in% rendered))

  published_rows <- c(sub(" MODEL $", "Published state", decisions[1L]),
                      decisions[3L], paste0(decisions[4L], "Published state"),
                      "2026-11-30,01,Caf\u00e9 | care,All ages,Published state")
  write_sources(published_rows)
  invisible(capture.output(audit_month(counties, states, csv, sources = sources)))
  published <- read_release(csv)
  stopifnot(identical(names(published), names(report)), all(published$Source == "Published state"),
            all(published[10:11] == ""), all(published[13:15] == ""))
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  stopifnot(table_header %in% rendered, any(endsWith(rendered, " | Margin +/- 100.5 |")),
            published_note %in% rendered, !any(model_notes %in% rendered))

  write_sources(decisions[1L])
  invisible(capture.output(audit_month(counties, states, csv, sources = sources)))
  modeled <- read_release(csv)
  stopifnot(identical(names(modeled), names(report)), all(modeled[["Margin of error (people)"]] == ""),
            identical(modeled$Source, c("", "Model: weighted total", "", "")))
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  stopifnot(any(grepl(" | 2,010 | Interval ", rendered, fixed = TRUE)),
            all(model_notes %in% rendered), !published_note %in% rendered)

  state_rows[4L] <- sub("1,$", "0.8,Design memo", state_rows[4L])
  writeLines(enc2utf8(c(state_header, state_rows)), states, useBytes = TRUE)
  write_sources(c(evidence_rows, "2026-11-30,01,Caf\u00e9 | care,All ages,model,"), evidence_header)
  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  table <- rendered[startsWith(rendered, "|")]
  stopifnot(table[1L] == paste(table_header, "Overlap radius | Next step | Evidence |"),
            endsWith(table[4L], "| 0.6 |  |  |"), endsWith(table[6L], "| 0.8 |  |  |"))

  writeLines(c(header, "2026-11,01,01001,Uninsured,Under 65,5,40",
               "2026-11,01,01003,Uninsured,Under 65,3,40"), counties)
  writeLines(c(state_header,
               "2026-11,01,01000,Uninsured,Under 65,9,40,no,uncorrelated,Separate samples,1,"), states)
  write_sources("2026-11,01,Uninsured,Under 65,model")
  invisible(capture.output(review <- audit_month(counties, states, review_path)))
  invisible(capture.output(audit_month(counties, states, csv, sources = sources)))
  release <- read_release(csv)
  adjustment <- "The model interval extends below zero. The lower bound is shown as 0 people."
  upper <- ceiling(review[["Interval upper"]])
  stopifnot(review[["Interval lower"]] < 0,
            release[["Release status"]] == "Ready to publish",
            release$People == "9",
            "Negative model bounds are displayed as zero in release CSV" = release[["Interval lower (people)"]] == "0",
            as.numeric(release[["Interval upper (people)"]]) == upper,
            release[["Next step"]] == adjustment)

  invisible(capture.output(audit_month(counties, states, markdown, sources = sources)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  stopifnot(paste(table_header, "Next step |") %in% rendered,
            any(endsWith(rendered, paste("| Interval 0 to", upper, "|", adjustment, "|"))))
}

check_month_release()
cat("PASS monthly release preserves keys, shows next steps and evidence, and has fixed CSV headers\n")
