if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  read_month_inputs <- getFromNamespace("read_month_inputs", "benchmarkaudit")
}

test_month_inputs <- function() {
  county_path <- tempfile(fileext = "-counties.csv")
  state_path <- tempfile(fileext = "-states.csv")
  on.exit(unlink(c(county_path, state_path)))
  county_header <- paste(" period ,STATEFP, GEOID ,Indicator, UNIVERSE,estimate_n",
                         "MOE90_N,geo_level", sep = ",")
  state_header <- paste(county_header,
                        " county_CALIBRATED , COUNTY_ERROR_ASSUMPTION , COUNTY_ERROR_BASIS ",
                        " RADIUS , RADIUS_BASIS ", sep = ",")
  county <- '2026/02/28, 01 ,01001,caf\u00e9,Under 65,"1,250",30,county'
  second <- '2026-02-28,01,01003,cafe\u0301,Under 65,250.5,0,county'
  state <- paste('02/28/2026,01,01000,cafe\u0301,Under 65,"1,501",40,state',
                 ' NA ,Uncorrelated,"Split samples, design notes",1,', sep = ",")
  write_inputs <- function(counties = c(county, "", second), states = state) {
    writeLines(enc2utf8(c(paste0("\ufeff", county_header), "", counties)), county_path,
               useBytes = TRUE)
    writeLines(enc2utf8(c(state_header, states)), state_path, useBytes = TRUE)
  }
  expect_failure <- function(path, line, column, detail) {
    error <- tryCatch(read_month_inputs(county_path, state_path), error = identity)
    stopifnot(inherits(error, "error"))
    actual <- conditionMessage(error)
    fragments <- c(paste0(path, ", line ", line), column, detail)
    for (fragment in fragments) {
      if (!grepl(fragment, actual, fixed = TRUE)) {
        stop("Expected ", fragment, " in: ", actual)
      }
    }
  }

  write_inputs(c(county, "", second, "2026-03,01,01001,Screening,Under 65,100,5,county"),
               c(state, "2026-03,01,01000,Screening,Under 65,103,5,state,no,,,0.6,Bound memo"))
  tables <- read_month_inputs(county_path, state_path)
  stopifnot(
    identical(names(tables$county$data),
              c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE", "ESTIMATE_N", "MOE90_N")),
    identical(tables$county$data$GEOID, c("01001", "01003", "01001")),
    identical(tables$county$data$STATEFP, c(" 01 ", "01", "01")),
    identical(tables$county$data$PERIOD, c("2026/02/28", "2026-02-28", "2026-03")),
    identical(tables$county$data$ESTIMATE_N, c(1250, 250.5, 100)),
    identical(tables$county$data$MOE90_N, c(30, 0, 5)),
    identical(tables$county$rows, paste0(county_path, ", line ", c(3, 5, 6))),
    identical(tables$state$data$STATEFP, c("01", "01")),
    identical(tables$state$data$INDICATOR, c("cafe\u0301", "Screening")),
    identical(tables$state$data$PERIOD, c("02/28/2026", "2026-03")),
    identical(tables$state$data$RADIUS, c(1, 0.6)),
    identical(tables$state$data$COUNTY_CALIBRATED, c("unknown", "no")),
    identical(tables$state$data$COUNTY_ERROR_ASSUMPTION, c("uncorrelated", "unknown")),
    identical(tables$state$data$COUNTY_ERROR_BASIS, c("Split samples, design notes", "")),
    identical(tables$county$key, tables$state$key[c(1L, 1L, 2L)])
  )

  write_inputs(c(county, "", sub("01003", "01001", second, fixed = TRUE)))
  expect_failure(county_path, 5, "GEOID", "duplicate county")
  write_inputs(states = c(state, state))
  expect_failure(state_path, 3, "PERIOD", "duplicate state")
  write_inputs(states = sub("02/28/2026", "2026-03-01", state, fixed = TRUE))
  expect_failure(county_path, 3, "PERIOD", "add a state row")
  write_inputs(states = c(state, sub("02/28/2026", "2026-03-01", state, fixed = TRUE)))
  expect_failure(state_path, 3, "PERIOD", "add county rows")
  write_inputs(c(county, "", sub("2026-02-28", "2026-02-30", second, fixed = TRUE)))
  expect_failure(county_path, 5, "PERIOD", "valid date")
  write_inputs(c(county, "", sub("01003", "", second, fixed = TRUE)))
  expect_failure(county_path, 5, "GEOID", "enter the original")
  write_inputs(c(county, "", sub("250.5", '"12,50"', second, fixed = TRUE)))
  expect_failure(county_path, 5, "ESTIMATE_N", "Use groups of three")
  write_inputs(c(county, "", sub("250.5", "-250", second, fixed = TRUE)))
  expect_failure(county_path, 5, "ESTIMATE_N", "nonnegative")
  write_inputs(c(sub('",30', '",0', county, fixed = TRUE), "", second))
  expect_failure(county_path, 3, "MOE90_N", "positive county margin")
  write_inputs(states = sub('",40', '",0', state, fixed = TRUE))
  expect_failure(state_path, 2, "MOE90_N", "positive state margin")
  write_inputs(states = sub(",1,$", ",1.1,", state))
  expect_failure(state_path, 2, "RADIUS", "from 0 to 1")
  write_inputs(states = sub(" NA ", "maybe", state, fixed = TRUE))
  expect_failure(state_path, 2, "COUNTY_CALIBRATED", "yes, no, or unknown")
  write_inputs(states = sub("Uncorrelated", "guess", state, fixed = TRUE))
  expect_failure(state_path, 2, "COUNTY_ERROR_ASSUMPTION", "uncorrelated, correlated, or unknown")
  write_inputs()
  writeLines(c(sub("MOE90_N", "other", county_header, fixed = TRUE), county), county_path,
             useBytes = TRUE)
  expect_failure(county_path, 1, "MOE90_N", "add a MOE90_N column")
  writeLines(c(sub("MOE90_N", "geoid", county_header, fixed = TRUE), county),
             county_path, useBytes = TRUE)
  expect_failure(county_path, 1, "GEOID", "keep one GEOID column")

  mixed_header <- paste("RELEASE_MONTH", "STATE_FIPS", county_header,
                        "COUNT_PEOPLE", "MARGIN90_PEOPLE", sep = ",")
  mixed_county <- paste("old month", "99", county, "9999", "999", sep = ",")
  writeLines(enc2utf8(c(mixed_header, mixed_county)), county_path, useBytes = TRUE)
  exact <- read_month_inputs(county_path, state_path)$county$data
  stopifnot(exact$PERIOD == "2026/02/28", exact$STATEFP == " 01 ",
            exact$ESTIMATE_N == 1250, exact$MOE90_N == 30)
  writeLines(enc2utf8(c(mixed_header, sub('"1,250"', "invalid", mixed_county, fixed = TRUE))),
             county_path, useBytes = TRUE)
  expect_failure(county_path, 2, "ESTIMATE_N", "enter a finite")
  ambiguous_header <- sub(" period ", "RELEASE PERIOD", mixed_header, fixed = TRUE)
  writeLines(enc2utf8(c(ambiguous_header, mixed_county)), county_path, useBytes = TRUE)
  expect_failure(county_path, 1, "PERIOD", "duplicate column")

  writeLines(county_header, county_path)
  expect_failure(county_path, 1, "column 1", "add at least one data row")
  writeLines("", county_path)
  expect_failure(county_path, 1, "1", "add a CSV header")
}

test_month_inputs()
cat("PASS monthly CSV keys, dates, values, and file locations\n")
