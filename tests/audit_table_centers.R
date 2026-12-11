if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

local({
  csv <- tempfile(fileext = ".csv")
  on.exit(unlink(csv))
  writeLines(c("Region,Estimate,Standard error", "North Coast,42180,680",
               "Central,33840,780", "Lake District,19875,555", "Southern,29410,745"), csv)
  audit <- audit_table(csv, 124960, 960)
  default <- audit_row(audit, units = "members")
  exported <- audit_row(audit, units = "members", centers = TRUE)
  stopifnot(identical(names(exported), c(names(default), "direct_center", "benchmark_center")),
            identical(exported[names(default)], default),
            exported$direct_center == 125305,
            exported$benchmark_center == 124960,
            exported$adopted_center == 124960)
  saved <- capture.output(utils::write.csv(exported, row.names = FALSE))
  recovered <- utils::read.csv(text = saved)
  stopifnot(recovered$direct_center == 125305, recovered$benchmark_center == 124960)
})
cat("PASS audit CSV can include both original source centers\n")

local({
  csv <- tempfile(fileext = ".csv")
  on.exit(unlink(csv))
  writeBin(charToRaw(enc2utf8(paste0("\ufeffestimate;Point estimate;se;Standard error;area\r\n",
                                    "0,125;999,5;2,5;700,0;C\u00f4te\r\n"))), csv)
  audit <- audit_table(csv, -0.375, 2.25, csv2 = TRUE)
  reviewed <- audit_row(audit, units = "members", design = list(county_calibrated = "no"),
                        centers = TRUE)
  stopifnot(reviewed$direct_center == 0.125, reviewed$benchmark_center == -0.375,
            reviewed$adopted_center == -0.375)

  writeLines(c("area,estimate,se", "North,1e16,1e16", "Midlands,1.125,0",
               "South,-1e16,0"), csv)
  audit <- audit_table(csv, -1.375, 1e16)
  exported <- audit_row(audit, centers = TRUE)
  direct_midpoint <- (exported$direct_lower + exported$direct_upper) / 2
  benchmark_midpoint <- (exported$benchmark_lower + exported$benchmark_upper) / 2
  stopifnot(exported$direct_center == 1.125, exported$benchmark_center == -1.375,
            exported$direct_center != direct_midpoint, exported$benchmark_center != benchmark_midpoint)

  writeLines(c("estimate,Point estimate,se", ",999,7"), csv)
  error <- tryCatch(audit_table(csv, 5, 2), error = conditionMessage)
  stopifnot(is.character(error),
            grepl("line 2, column 'estimate': value is missing", error, fixed = TRUE))

  for (invalid in list(NA, NULL, "TRUE", c(TRUE, FALSE))) {
    error <- tryCatch(audit_row(audit, centers = invalid), error = conditionMessage)
    stopifnot(identical(error, "centers must be TRUE or FALSE"))
  }
  saved <- audit
  attr(saved, "source_centers") <- NULL
  saved <- unserialize(serialize(saved, NULL))
  stopifnot(identical(audit_row(saved), audit_row(audit)))
  error <- tryCatch(audit_row(saved, centers = TRUE), error = conditionMessage)
  stopifnot(is.character(error), grepl("Run audit_table()", error, fixed = TRUE))
})
cat("PASS audit CSV preserves centers at input and precision boundaries\n")
