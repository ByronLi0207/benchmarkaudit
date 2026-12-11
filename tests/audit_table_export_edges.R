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

test_csv2_survey_export <- function() {
  with_export(paste0("\ufeffRegion;Estimate;Standard error;Quality\r\n",
                     "C\u00f4te-Nord;1700,500;52,500;Ready\r\n",
                     '"South; inland";1425,250;44,250;Ready\r\n'), function(path) {
    result <- audit_table(path, 3130, 60, csv2 = TRUE)
    standard <- audit_table(data.frame(estimate = c(1700.500, 1425.250), se = c(52.500, 44.250)),
                            3130, 60)
    stopifnot(identical(result$comparison, standard$comparison),
              identical(attr(result, "input_columns"), c("Region", "Estimate", "Standard error")))
    export_error(audit_table(path, 3130, 60), "uses semicolons as separators", "use csv2 = TRUE")
  })
}

test_rse_boundaries <- function() {
  with_export(paste0('\ufeffRegion,estimate,Relative standard error (%)\r\n',
                     'C\u00f4te,"1,250.50",2.5%\r\n'), function(path) {
    result <- audit_table(path, 1250.5, 40)
    stopifnot(abs(sqrt(result$audit$local_variance) - 31.2625) < 1e-12)
  })
  with_export("area,estimate,se,RSE (%),CV %\nBay,100,5,stale,stale\n", function(path) {
    stopifnot(audit_table(path, 100, 10)$audit$local_variance == 25)
  })
  with_export("area,estimate,RSE (%),CV %\nBay,100,2.5,3\n", function(path) {
    export_error(audit_table(path, 100, 10), "line 1", "ambiguous uncertainty columns")
  })
  with_export('area,estimate,RSE (%)\nBay,100,"2,220%"\n', function(path) {
    export_error(audit_table(path, 100, 10), "line 2, column 'RSE (%)'",
                 "use a decimal point", "omit thousands separators")
  })
  with_export("area,estimate,RSE (%)\nBay,1e-200,1e-200\nCove,100,2.5\n", function(path) {
    export_error(audit_table(path, 100, 10), "line 2, column 'RSE (%)'",
                 "converted standard error is out of numeric range")
  })
  with_export("area,estimate,RSE (%)\nBay,1e-200,0\nCove,100,2.5\n", function(path) {
    stopifnot(audit_table(path, 100, 10)$audit$local_variance == 6.25)
  })
}

test_csv2_boundaries <- function() {
  with_export(paste0('\ufeffarea;estimate;Point Estimate;se;Standard error\r\n',
                     '"C\u00f4te; Nord";12,345;unused;2,500;unused\r\n'), function(path) {
    result <- audit_table(path, 12.345, 10, csv2 = TRUE)
    stopifnot(result$interval$center == 12.345, result$audit$local_variance == 6.25)
  })
  with_export("area;estimate;RSE (%)\nBay;1250,50;2,5%\n", function(path) {
    result <- audit_table(path, 1250.5, 40, csv2 = TRUE)
    stopifnot(abs(sqrt(result$audit$local_variance) - 31.2625) < 1e-12)
  })
  with_export("area;estimate;se\nBay;1.250,50;2,5\n", function(path) {
    export_error(audit_table(path, 1250.5, 40, csv2 = TRUE), "line 2, column 'estimate'",
                 "use a decimal comma", "omit thousands separators")
  })
  with_export("area;estimate;se;Standard error\n\nBay;100;;2,5\n", function(path) {
    export_error(audit_table(path, 100, 40, csv2 = TRUE), "line 3, column 'se'", "value is missing")
  })
  with_export("area;estimate;Low CI;High CI\nBay;100,00;98,00;102,01\n", function(path) {
    result <- audit_table(path, 100, 40, csv2 = TRUE)
    stopifnot(abs(result$comparison["Direct total", "width"] - 4.01) < 1e-12)
  })
  with_export("area;estimate;Low CI;High CI\nBay;100,000;98,000;102,010\n", function(path) {
    export_error(audit_table(path, 100, 40, csv2 = TRUE), "line 2", "must be symmetric")
  })
  exports <- list(
    list("CV %", "1e-200;1e-200", "100;2,5", list()),
    list("moe", "1;5e-324", "100;2,5", list(moe_level = 0.999)),
    list("Low CI;High CI", "0;-5e-324;5e-324", "100;90;110", list(ci_level = 0.999))
  )
  for (export in exports) {
    with_export(paste0("area;estimate;", export[[1L]], "\nBay;", export[[2L]],
                       "\nCove;", export[[3L]], "\n"), function(path) {
      arguments <- c(list(path, 100, 40, csv2 = TRUE), export[[4L]])
      export_error(do.call(audit_table, arguments), "line 2",
                   "converted standard error is out of numeric range")
    })
  }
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
test_csv2_survey_export()
test_rse_boundaries()
test_csv2_boundaries()
cat("PASS regional exports check alias and numeric boundaries\n")
