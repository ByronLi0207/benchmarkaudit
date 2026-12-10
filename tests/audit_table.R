if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

check <- function(actual, expected, tolerance = 1e-8) {
  stopifnot(isTRUE(all.equal(actual, expected, tolerance = tolerance)))
}

regions <- data.frame(area = c("North", "South"), estimate = c(1200, 850),
                      se = c(30, 40))
total <- 2075
radius <- 0.3
level <- 0.9
result <- audit_table(regions, total, 40, radius, level)

# Compute the audit from the GLS information of two unbiased totals over
# the admissible correlations. This does not use the package's audit solver.
local_variance <- 30^2 + 40^2
covariance <- function(rho) {
  matrix(c(local_variance, rho * 50 * 40, rho * 50 * 40, 40^2), 2)
}
gls_gain <- function(rho) {
  1 - 1 / (local_variance * sum(solve(covariance(rho), c(1, 1))))
}
correlations <- seq(-radius, radius, length.out = 2001)
check(result$audit$local_variance, local_variance)
check(result$audit$independent_gain, gls_gain(0))
check(result$audit$guaranteed_gain, min(vapply(correlations, gls_gain, 0.0)))

# For each candidate weight, evaluate its error variance at both ends of the
# correlation range. The variance is linear in correlation for fixed weights.
weights <- seq(0, 1, length.out = 20001)
worst_risk <- vapply(weights, function(weight) {
  coefficients <- c(1 - weight, weight)
  max(sum(coefficients * (covariance(-radius) %*% coefficients)),
      sum(coefficients * (covariance(radius) %*% coefficients)))
}, 0.0)
best <- which.min(worst_risk)
center <- (1 - weights[best]) * 2050 + weights[best] * total
margin <- qnorm((1 + level) / 2) * sqrt(worst_risk[best])
stopifnot(abs(result$interval$benchmark_weight - weights[best]) <= 0.00005,
          abs(result$interval$lower - (center - margin)) < 0.002,
          abs(result$interval$upper - (center + margin)) < 0.002)
check(result$interval$sd^2, worst_risk[best])
cat("PASS table audit and interval agree with GLS and a weight grid\n")

for (case in list(c(40, 1, 0.36), c(80, 0, 0), c(50, 0, 0))) {
  boundary <- audit_table(regions, total, case[1], radius = 1)
  check(boundary$interval$benchmark_weight, case[2])
  check(boundary$audit$guaranteed_gain, case[3])
  values <- (1 - case[2]) * c(2050, 50) + case[2] * c(total, case[1])
  check(c(boundary$interval$center, boundary$interval$sd), values)
}
single <- audit_table(data.frame(ESTIMATE = 1200, SE = 30), total, 40, radius)
check(single$audit$local_variance, 900)
with_exact_region <- audit_table(data.frame(estimate = c(1200, 850), se = c(0, 30)),
                                 total, 40, radius)
check(with_exact_region$interval$sd, single$interval$sd)

table_error <- function(expr, ...) {
  error <- tryCatch({force(expr); NULL}, error = identity)
  stopifnot(inherits(error, "error"))
  for (message in c(...)) {
    if (!grepl(message, conditionMessage(error), fixed = TRUE)) {
      stop("Expected ", message, " in: ", conditionMessage(error))
    }
  }
}

check_csv <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  write_csv <- function(text) writeBin(charToRaw(enc2utf8(text)), path)

  write_csv(paste0("\ufeff\r\n ArEa ,SE, Estimate,notes\r\n\r\n",
                   '"North, district",30,"1,200","A ""quoted"" label"\r\n',
                   'South,4e1,850,\r\n'))
  check(audit_table(path, total, 40, radius, level), result)

  write_csv("area,estimate,se\r\nNorth,1200,30\r\n\r\nSouth,850")
  table_error(audit_table(path, total, 40, radius), "line 4", "column 'se'")
  write_csv("\ufeff\r\narea,estimate\r\nNorth,1200\r\n")
  table_error(audit_table(path, total, 40, radius), "line 2", "column 'se'")
  write_csv('area,estimate,se\nNorth,"1,20",30\n')
  table_error(audit_table(path, total, 40, radius), "line 2", "column 'estimate'")
  write_csv("area,estimate,se\nNorth,1,200,30\n")
  table_error(audit_table(path, total, 40, radius), "line 2", "column 4")
  write_csv('area,estimate,se\nNorth,"1,200"3,30\n')
  table_error(audit_table(path, total, 40, radius), "line 2", "column 2")
  write_csv('area,estimate,se\nNorth,1200,"1,030.50"')
  scaled <- audit_table(path, total, 40, radius)
  check(scaled$audit$local_variance, 1030.5^2)
  write_csv("area,estimate,se\nNorth,1200,30\nNorth,850,40\n")
  table_error(audit_table(path, total, 40, radius), "line 3", "column 'area'")
}

check_csv()
table_error(audit_table(data.frame(estimate = 1200, SE = NA), total, 40, radius),
            "row 1", "column 'se'")
table_error(audit_table(data.frame(estimate = 1200, se = -30), total, 40, radius),
            "row 1", "column 'se'")
table_error(audit_table(data.frame(estimate = 1200, se = 0), total, 40, radius),
            "row 1", "column 'se'")
table_error(audit_table(data.frame(estimate = 1200, SE = 30, se = 40), total, 40, radius),
            "header", "column 'se'")
cat("PASS table input handles spreadsheet CSVs and reports bad fields\n")
