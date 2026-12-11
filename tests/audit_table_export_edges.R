if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

with_export <- function(csv, check) {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeBin(charToRaw(enc2utf8(csv)), path)
  check(path)
}

export_error <- function(expr, ...) {
  error <- tryCatch({force(expr); NULL}, error = identity)
  if (!inherits(error, "error")) stop("Expected the export to be rejected")
  for (text in c(...)) {
    if (!grepl(text, conditionMessage(error), fixed = TRUE)) {
      stop("Expected ", text, " in: ", conditionMessage(error))
    }
  }
}

test_alias_spacing <- function() {
  with_export("Region,Point  Estimate,CV\u202f%\r\nBay,430,2.5\r\n", function(path) {
    result <- audit_table(path, 425, 20)
    stopifnot(result$audit$local_variance == 10.75^2,
              identical(attr(result, "input_columns"), c("Region", "Point  Estimate", "CV\u202f%")))
  })
}

test_same_source_aliases <- function() {
  with_export("Region,Point Estimate,Std. Error,Standard Error\nBay,430,12,30\n", function(path) {
    export_error(audit_table(path, 425, 20), "line 1, column 'Std. Error' (3)",
                 "'Standard Error' (4)", "keep one column")
  })
}

test_different_source_aliases <- function() {
  with_export("Region,Point Estimate,Standard Error,CV %\nBay,430,12,2.5\n", function(path) {
    export_error(audit_table(path, 425, 20), "line 1, column 'Standard Error' (3)",
                 "'CV %' (4)", "keep one uncertainty source")
  })
}

test_unrecognized_headers <- function() {
  with_export("Region,Monthly Total,Published Error\nBay,430,12\n", function(path) {
    export_error(audit_table(path, 425, 20), "line 1, column 'estimate'",
                 "required columns are missing", "either 'se' or 'moe'")
  })
}

test_missing_confidence_limit <- function() {
  with_export("Region,Point Estimate,Lower confidence limit\nBay,100,90\n", function(path) {
    export_error(audit_table(path, 105, 20), "line 1, column 'Lower confidence limit' (3)",
                 "supply both lower and upper", "add a 'High CI' column")
  })
}

test_repaired_duplicate_alias <- function() {
  with_export("Region,Point Estimate,Standard error,Standard error\nBay,430,12,30\n", function(path) {
    export_error(audit_table(utils::read.csv(path), 425, 20),
                 "header, column 'Standard.error' (3)", "'Standard.error.1' (4)", "keep one column")
  })
}

test_asymmetric_confidence_limits <- function() {
  with_export("Region,Point Estimate,Low CI,High CI\nBay,100,80,125\n", function(path) {
    export_error(audit_table(path, 105, 20), "line 2, column 'Low CI' and 'High CI'",
                 "symmetric around the estimate", "supply a standard error instead")
  })
  with_export("Region,Point Estimate,Low CI,High CI\nBay,100,90,111\n", function(path) {
    stopifnot(audit_table(path, 105, 20)$comparison$width[1L] == 21)
  })
  with_export("Region,Point Estimate,Low CI,High CI\nBay,1.000e2,9.000e1,1.110e2\n",
              function(path) {
    export_error(audit_table(path, 105, 20), "line 2", "symmetric around the estimate")
  })
}

test_tiny_cv_percentage <- function() {
  with_export("Region,Point Estimate,CV %\nBay,1e308,1e-323\n", function(path) {
    result <- audit_table(path, 1e308, 1e-17)
    # The parsed CV is two units of the smallest positive double.
    expected <- 9.764034496021123e-35
    stopifnot(abs(result$audit$local_variance / expected - 1) < 1e-14)
  })
}

test_numeric_input_underflow <- function() {
  with_export("Region,Point Estimate,CV %\nBay,1e308,1e-330\nCape,1,5\n", function(path) {
    export_error(audit_table(path, 1e308, 0.07), "line 2, column 'CV %'",
                 "out of numeric range", "provide standard errors in an 'se' column")
  })
}

test_localized_number_error <- function() {
  with_export("Region,Point Estimate,Standard Error\nBay,1\u202f430.25,12\n", function(path) {
    export_error(audit_table(path, 1430, 20), "line 2, column 'Point Estimate'",
                 "remove spaces within numbers", "use a decimal point")
  })
}

test_unclosed_quoted_field <- function() {
  with_export('Region,Estimate,Standard Error\r\n"Bay,430,12\r\n', function(path) {
    export_error(audit_table(path, 425, 20), "line 2, column 1",
                 "close quoted fields on the same line", "double quotes inside")
  })
}

test_alias_spacing()
test_same_source_aliases()
test_different_source_aliases()
test_unrecognized_headers()
test_missing_confidence_limit()
test_repaired_duplicate_alias()
test_asymmetric_confidence_limits()
test_tiny_cv_percentage()
test_numeric_input_underflow()
test_localized_number_error()
test_unclosed_quoted_field()
cat("PASS regional exports check alias and numeric boundaries\n")
