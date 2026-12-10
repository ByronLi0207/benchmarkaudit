if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

counties <- data.frame(estimate = c(600, 400), se = c(30, 40))
result <- audit_table(counties, 1000, 80, radius = 1)
design <- list(county_calibrated = "yes", county_error_assumption = "unknown",
               county_error_basis = "Monthly release gives marginal errors.")
row <- audit_row(result, units = "people", design = design)
stopifnot(row$choice == "direct", row$review_status == "Review needed",
          row$county_calibrated == "yes", row$county_error_assumption == "unknown",
          row$county_error_model == "Zero county error covariance.",
          row$county_error_basis == design$county_error_basis,
          grepl("Full correlation range", row$radius_basis, fixed = TRUE),
          grepl("design variance", row$review_checks, fixed = TRUE),
          grepl("county error covariance", row$review_checks, fixed = TRUE))

console <- capture.output(print(result, design = design))
stopifnot(grepl("direct total", console[1L], fixed = TRUE),
          any(grepl(row$review_status, console, fixed = TRUE)),
          any(grepl(row$review_checks, console, fixed = TRUE)),
          any(grepl(row$county_error_model, console, fixed = TRUE)),
          any(grepl("Selected by model", console, fixed = TRUE)),
          any(grepl(row$county_error_basis, console, fixed = TRUE)),
          any(grepl(row$radius_basis, console, fixed = TRUE)))

result <- audit_table(counties, 1020, 50, radius = 0.6)
design <- list(county_calibrated = "no", county_error_assumption = "uncorrelated",
               county_error_basis = "Separate county samples.",
               radius_basis = "Design overlap cannot exceed 0.6.")
row <- audit_row(result, units = "people", design = design)
stopifnot(row$choice == "weighted", row$review_status == "No open assumption checks",
          row$review_checks == "", row$radius_basis == design$radius_basis)

design$radius_basis <- ""
design$county_error_basis <- " "
row <- audit_row(result, design = design)
stopifnot(grepl("overlap radius", row$review_checks, fixed = TRUE),
          grepl("zero county error covariance", row$review_checks, fixed = TRUE))

design$county_error_assumption <- "correlated"
row <- audit_row(result, design = design)
stopifnot(grepl("account for county error covariance", row$review_checks, fixed = TRUE))

result <- audit_table(counties, 3000, 50, radius = 1)
row <- audit_row(result, design = list())
stopifnot(row$choice == "review", row$review_status == "Review needed",
          grepl("period and coverage", row$review_checks, fixed = TRUE),
          grepl("whether county estimates were calibrated", row$review_checks, fixed = TRUE))

for (bad in list(list(county_calibrated = "probably"),
                 list(county_error_assumption = "independent"),
                 list(radius_basis = c("a", "b")), list(radius_note = "typo"))) {
  error <- tryCatch(audit_row(result, design = bad), error = conditionMessage)
  stopifnot(is.character(error), grepl("design", error, fixed = TRUE))
}
cat("PASS design notes carry model assumptions and pending checks into the row and console\n")
