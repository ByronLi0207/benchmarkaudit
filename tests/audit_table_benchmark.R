if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

test_benchmark_csv <- function() {
  regions <- data.frame(estimate = c(4050, 2820, 3515),
                        `RSE (%)` = c(3.2, 3.8, 4.1), check.names = FALSE)
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("estimate,RSE (%),period", "10420,1.6,2026-12-06"), path)

  result <- audit_table(regions, path)
  expected <- audit_table(regions, 10420, 166.72)
  stopifnot(isTRUE(all.equal(audit_row(result), audit_row(expected))),
            any(grepl("Benchmark columns: 'estimate', 'RSE (%)'.",
                      capture.output(print(result)), fixed = TRUE)))
}

test_benchmark_csv()
cat("PASS a one-row benchmark CSV reproduces the numeric benchmark audit\n")

test_benchmark_csv_boundaries <- function() {
  regions <- tempfile(fileext = ".csv")
  benchmark <- tempfile(fileext = ".csv")
  on.exit(unlink(c(regions, benchmark)))
  writeBin(charToRaw(enc2utf8("\ufeffarea;estimate;se\r\nC\u00f4te-Nord;1250,50;42,25\r\n")),
           regions)
  csv <- paste0("\ufeffarea;estimate;Point Estimate;se;Standard error;RSE (%)\r\n",
                "Qu\u00e9bec;1255,75;unused;31,25;unused;unused")
  writeBin(charToRaw(enc2utf8(csv)), benchmark)
  result <- audit_table(regions, benchmark, csv2 = TRUE)
  expected <- audit_table(regions, 1255.75, 31.25, csv2 = TRUE)
  stopifnot(identical(audit_row(result), audit_row(expected)),
            identical(attr(result, "benchmark_columns"), c("estimate", "se")))

  districts <- data.frame(estimate = 10400, se = 200)
  expect_error <- function(csv, message) {
    if (!is.null(csv)) writeLines(csv, benchmark)
    error <- tryCatch(audit_table(districts, benchmark), error = conditionMessage)
    stopifnot(is.character(error), grepl(message, error, fixed = TRUE))
  }
  expect_error(NULL, "the header uses semicolons as separators")
  expect_error(c("estimate,Point Estimate,se,Standard error", "", "1255.75,unused,,31.25"),
               "line 3, column 'se': value is missing")
  expect_error(c("estimate,se", "10420,166.72", "", "10400,180"),
               "line 4, column 'estimate': supply exactly one benchmark row")
  expect_error("estimate,se", "line 1, column 'estimate': supply exactly one benchmark row")
  expect_error(c("estimate,Standard error,RSE (%)", "10420,166.72,1.6"),
               "ambiguous uncertainty columns")
  expect_error(c("estimate,SE,se", "10420,166.72,180"), "duplicate column matches")
  expect_error(c("estimate,RSE (%)", '10420,"1,600%"'), "omit thousands separators")
  expect_error(c("estimate,RSE (%)", "10420,0"), "the benchmark standard error must be positive")
  expect_error(c("estimate,RSE (%)", "1e-200,1e-200"), "converted standard error is out of numeric range")
  error <- tryCatch(audit_table(districts, benchmark, 166.72), error = conditionMessage)
  stopifnot(identical(error, "Omit benchmark_se when benchmark is a CSV path"))
}

test_benchmark_csv_boundaries()
cat("PASS benchmark CSV validates row count, numeric format and column conflicts\n")

test_benchmark_moe_levels <- function() {
  districts <- tempfile(fileext = ".csv")
  city <- tempfile(fileext = ".csv")
  on.exit(unlink(c(districts, city)))
  writeLines(c("area,estimate,moe,Standard error",
               "Core,6480,470,unused", "North,4730,390,unused", "South,3675,365,unused"),
             districts)
  writeLines(c("estimate,moe,Point estimate,Standard error", "15020,650,unused,unused"), city)

  mixed <- audit_table(districts, city, moe_level = 0.95, benchmark_moe_level = 0.90)
  expected <- audit_table(districts, 15020, 650 / stats::qnorm(0.95), moe_level = 0.95)
  row <- audit_row(mixed, centers = TRUE)
  stopifnot(isTRUE(all.equal(row, audit_row(expected, centers = TRUE), tolerance = 1e-12)),
            identical(row$choice, "direct"),
            identical(row$direct_center, 14885),
            identical(attr(mixed, "benchmark_columns"), c("estimate", "moe")))

  shared <- audit_table(districts, city, moe_level = 0.95)
  explicit_shared <- audit_table(districts, city, moe_level = 0.95, benchmark_moe_level = 0.95)
  stopifnot(identical(audit_row(shared), audit_row(explicit_shared)),
            identical(audit_row(shared)$choice, "benchmark"))

  invalid <- tryCatch(audit_table(districts, city, benchmark_moe_level = 1),
                      error = conditionMessage)
  stopifnot(identical(invalid, "benchmark_moe_level must be strictly between zero and one"))

  writeLines(c("estimate,se,moe", "15020,380,unused"), city)
  se <- audit_table(districts, city, moe_level = 0.95, benchmark_moe_level = 0.90)
  expected <- audit_table(districts, 15020, 380, moe_level = 0.95)
  stopifnot(identical(audit_row(se), audit_row(expected)))
}

test_benchmark_moe_levels()
cat("PASS benchmark CSV can use a different input margin level\n")
