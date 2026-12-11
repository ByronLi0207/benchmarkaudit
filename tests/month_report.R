if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

check_month_report <- function() {
  folder <- tempfile()
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE))
  counties <- file.path(folder, "counties.csv")
  states <- file.path(folder, "states.csv")
  csv <- file.path(folder, "review.csv")
  csv_c_locale <- file.path(folder, "review-c-locale.csv")
  csv_without_notes <- file.path(folder, "review-without-notes.csv")
  markdown <- file.path(folder, "review.md")
  header <- "PERIOD,STATEFP,GEOID,INDICATOR,UNIVERSE,ESTIMATE_N,MOE90_N"
  writeLines(c(header, '11/30/2026,01,01001,No usual | care,Under 65,"1,250",30',
               "", "2026-11-30,01,01003,No usual | care,Under 65,750,40",
               "2026-11,02,02001,Uninsured,Under 65,600,12",
               "2026-11,02,02003,Uninsured,Under 65,400,16"), counties, useBytes = TRUE)
  writeLines(c(paste0(header, ",COUNTY_CALIBRATED,COUNTY_ERROR_ASSUMPTION,",
                      "COUNTY_ERROR_BASIS,RADIUS,RADIUS_BASIS"),
               "2026-11,02,02000,Uninsured,Under 65,1000,50,yes,unknown,Marginal errors only,1,",
               paste0('"2026-11-30",01,01000,No usual | care,Under 65,2020,50,no,uncorrelated,',
                      '"Design memo ""Caf\u00e9 example"", separate samples",0.6,Design limit | 0.6')),
             states, useBytes = TRUE)

  console <- capture.output(result <- audit_month(counties, states, csv))
  stopifnot(length(console) == 2L, console[1L] == "1 of 2 groups need review.",
            chartr("\\", "/", console[2L]) == paste0("Wrote ", chartr("\\", "/", csv)))
  connection <- file(csv, "rb")
  bom <- readBin(connection, "raw", 3L)
  close(connection)
  stopifnot(identical(bom, as.raw(c(239, 187, 191))))
  # Load the writer before changing locale so R can read its package path.
  write_report <- if (identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
    write_month_report
  } else {
    getFromNamespace("write_month_report", "benchmarkaudit")
  }
  locale <- Sys.getlocale("LC_CTYPE")
  Sys.setlocale("LC_CTYPE", "C")
  tryCatch(write_report(result, csv_c_locale, TRUE), finally = Sys.setlocale("LC_CTYPE", locale))
  stopifnot(identical(readBin(csv, "raw", n = file.size(csv)),
                      readBin(csv_c_locale, "raw", n = file.size(csv_c_locale))))
  lines <- readLines(csv, encoding = "UTF-8")
  lines[1L] <- sub("^\ufeff", "", lines[1L])
  report <- utils::read.csv(text = lines, colClasses = "character", check.names = FALSE, encoding = "UTF-8")
  stopifnot(identical(report$PERIOD, c("2026-11", "2026-11-30")),
            identical(report$STATEFP, c("02", "01")),
            identical(report$GEOID, c("02000", "01000")),
            identical(report$INDICATOR, c("Uninsured", "No usual | care")),
            identical(report$UNIVERSE, rep("Under 65", 2L)),
            identical(report[["Model choice"]], c("County sum", "Weighted total")),
            identical(report[["Review status"]], c("Review needed", "No open assumption checks")),
            all(report[["County error model"]] == "Zero county error covariance."),
            identical(report[["County error assessment"]], c("unknown", "uncorrelated")),
            report[["County error basis"]][2L] == 'Design memo "Caf\u00e9 example", separate samples',
            all(report$Units == "people"),
            all(as.numeric(report[["Input margin level"]]) == 0.90),
            all(as.numeric(report[["Confidence level"]]) == 0.95),
            as.numeric(report[["Overlap radius"]][2L]) == 0.6)

  # The 30/40 county margins combine to the same margin as the state (50).
  # Equal errors give an average, with worst-case variance 0.8 times either variance.
  expected_se <- 50 / stats::qnorm(0.95)
  expected_margin <- stats::qnorm(0.975) * sqrt(0.8) * expected_se
  actual <- as.numeric(report[2L, c("Modeled county sum standard error", "State standard error",
                                   "Model estimate", "Interval lower", "Interval upper",
                                   "State estimate weight")])
  expected <- c(expected_se, expected_se, 2010, 2010 - expected_margin,
                2010 + expected_margin, 0.5)
  stopifnot(max(abs(actual - expected)) < 1e-8)

  blank <- c("County error basis", "Overlap radius basis", "Checks to complete")
  result[[blank[1L]]] <- ""
  result[[blank[2L]]] <- NA_character_
  result[[blank[3L]]] <- ""
  write_report(result, csv_without_notes, TRUE)
  without_notes <- utils::read.csv(csv_without_notes, nrows = 0L, check.names = FALSE,
                                   fileEncoding = "UTF-8-BOM")
  stopifnot(identical(names(without_notes), setdiff(names(report), blank)))

  invisible(capture.output(audit_month(counties, states, markdown)))
  rendered <- readLines(markdown, encoding = "UTF-8")
  table_header <- paste0("| PERIOD | STATEFP | GEOID | INDICATOR | UNIVERSE | Model choice | ",
                         "Review status | Model estimate | Model interval | Checks to complete |")
  stopifnot(table_header %in% rendered,
            "Estimates and intervals are in people. Input margins are 90% and model intervals are 95%." %in% rendered,
            "The model assumes zero covariance between county errors." %in% rendered,
            any(grepl("2026-11 | 02 | 02000", rendered, fixed = TRUE)),
            any(grepl("No usual \\| care", rendered, fixed = TRUE)),
            any(grepl("Use the published design variance", rendered, fixed = TRUE)),
            !any(grepl("Design memo", rendered, fixed = TRUE)))

  state_names <- file.path(folder, "state-names.csv")
  named_markdown <- file.path(folder, "named-review.md")
  write_mapping <- function(lines) {
    content <- paste0("\ufeff", paste(lines, collapse = "\r\n"), "\r\n")
    writeBin(charToRaw(enc2utf8(content)), state_names)
  }
  write_mapping(c("STATEFP,State FIPS,state_fips,STATE_NAME,State Name",
                  '01,02,99,"C\u00f4te | East & <West>",Wrong name'))
  invisible(capture.output(named <- audit_month(counties, states, named_markdown,
                                                state_names = state_names,
                                                title = " Rider survey & review #1 <QA> ")))
  named_lines <- readLines(named_markdown, encoding = "UTF-8")
  stopifnot(named_lines[1L] == "# Rider survey &amp; review \\#1 &lt;QA&gt;",
            "State names come from state-names.csv." %in% named_lines,
            table_header %in% named_lines,
            any(grepl("| C\u00f4te \\| East &amp; &lt;West&gt; (01) |", named_lines, fixed = TRUE)),
            any(grepl("| 02 | 02000 |", named_lines, fixed = TRUE)),
            !any(grepl("Wrong name", named_lines, fixed = TRUE)),
            identical(named$STATEFP, c("02", "01")))

  for (mapping in list(c("State FIPS,state_fips,State Name", "01,02,Ambiguous"),
                       c("STATEFP,statefp,STATE_NAME", "01,02,Ambiguous"),
                       c("STATEFP,STATE_NAME", "01,"))) {
    write_mapping(mapping)
    error <- tryCatch(audit_month(counties, states, named_markdown, state_names = state_names),
                      error = conditionMessage)
    expected <- if (endsWith(mapping[2L], ",")) "enter the state name" else "duplicate column"
    stopifnot(is.character(error), grepl(expected, error, fixed = TRUE),
              identical(readLines(named_markdown, encoding = "UTF-8"), named_lines))
  }

  original <- readLines(csv)
  writeLines(c(header, "2026-11,02,02001,Uninsured,Under 65,wrong,12"), counties)
  error <- tryCatch(audit_month(counties, states, csv), error = conditionMessage)
  stopifnot(is.character(error), identical(readLines(csv), original))
}
check_month_report()
cat("PASS monthly CSV and Markdown preserve keys, design checks and an independently calculated interval\n")
