if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

test_regional_survey_export <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  export <- c("Region,Estimate,Standard error,Quality", "North,900,10,TRUE",
              "South,1100,20,pass", "East,1200,20,FALSE", "West,800,40,fail")
  writeLines(export, path)
  result <- audit_table(path, 4241, 30, radius = 1)
  output <- capture.output(print(result))
  stopifnot(result$audit$local_variance == 2500,
            any(grepl("Check the period and coverage", output, fixed = TRUE)),
            any(grepl("Input columns: 'Region', 'Estimate', 'Standard error'.", output, fixed = TRUE)))

  exported <- utils::read.csv(path)
  stopifnot(audit_table(exported, 4241, 30, radius = 1)$audit$local_variance == 2500)
  regional_se <- function(data, ...) sqrt(audit_table(data, 4241, 30, radius = 1, ...)$audit$local_variance)
  exported$se <- c(10, 20, 20, 40)
  exported$Standard.error <- "unused"
  exported$area <- exported$Region
  exported$Region <- "unused"
  exported$`CV %` <- "unused"
  exported$`Low CI` <- "unused"
  exported$`High CI` <- "unused"
  stopifnot(regional_se(exported) == 50)
  exported$moe <- exported$se * qnorm(0.95)
  exported$se <- NULL
  stopifnot(abs(regional_se(exported) - 50) < 1e-12)

  writeLines(c("Region,Estimate,CV %,Quality", "North,900,2%,TRUE",
               "South,1100,2.5,fail"), path)
  stopifnot(abs(regional_se(path) - sqrt(18^2 + 27.5^2)) < 1e-12)
  stopifnot(abs(regional_se(utils::read.csv(path)) - regional_se(path)) < 1e-12)
  cv <- data.frame(estimate = c(-900, 1100), CV = c("0.02", "2.5%"))
  stopifnot(abs(regional_se(cv) - regional_se(path)) < 1e-12)

  interval <- data.frame(Estimate = 100, `Low CI` = 100 - 20 * qnorm(0.95),
                         `High CI` = 100 + 20 * qnorm(0.95))
  stopifnot(abs(regional_se(interval, ci_level = 0.90) - 20) < 1e-12)

  error <- function(data) tryCatch({regional_se(data); ""}, error = conditionMessage)
  interval$Low.CI <- 110
  stopifnot(grepl("must bracket the estimate", error(interval), fixed = TRUE))
  interval$Low.CI <- 90
  interval$High.CI <- NULL
  stopifnot(grepl("both lower and upper", error(interval), fixed = TRUE))
  interval$Standard.error <- 10
  interval$CV <- "15%"
  stopifnot(grepl("ambiguous uncertainty columns", error(interval), fixed = TRUE))
  near_match <- data.frame(estimate = 100, standard_error_quality = 10)
  stopifnot(grepl("required column is missing", error(near_match), fixed = TRUE))
}
test_regional_survey_export()
cat("PASS regional exports resolve aliases, convert CV and CI, and prefer exact headers\n")

test_regional_rse_export <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("area,estimate,RSE (%)", "New England,0.53,8.59",
               "Middle Atlantic,1.25,7.53"), path)
  result <- audit_table(path, 1.78, 0.1)
  expected_variance <- (0.53 * 0.0859)^2 + (1.25 * 0.0753)^2
  stopifnot(abs(result$audit$local_variance - expected_variance) < 1e-14,
            identical(attr(result, "input_columns"), c("area", "estimate", "RSE (%)")))
}
test_regional_rse_export()
cat("PASS regional exports use percentage relative standard errors\n")
