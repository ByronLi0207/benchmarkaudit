if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

# With equal standard errors, the least favorable correlation is the
# overlap bound. The minimum gain is (1 - radius) / 2.
regions <- data.frame(estimate = 0, se = 2e-162)
for (radius in c(0, 0.5, 1)) {
  result <- audit_table(regions, 0, 2e-162, radius)
  stopifnot(abs(result$audit$independent_gain - 0.5) < 1e-14,
            abs(result$audit$guaranteed_gain - (1 - radius) / 2) < 1e-14,
            result$audit$zero_gain_radius == 1,
            result$audit$zero_gain_feasible,
            abs(result$interval$sd / (2e-162 * sqrt((1 + radius) / 2)) - 1) < 1e-14)
}

# Different standard errors can have identical rounded subnormal variances.
benchmark_se <- sqrt(2^-1074)
result <- audit_table(data.frame(estimate = 0, se = 2.4e-162), 0, benchmark_se, 1)
stopifnot(!result$audit$zero_gain_feasible,
          abs(result$audit$guaranteed_gain - (1 - (benchmark_se / 2.4e-162)^2)) < 1e-14)
cat("PASS table audit preserves gains when its variance is subnormal\n")

result <- audit_table(data.frame(estimate = 0, se = 1e154), 0, 1e-155, 1e-320)
stopifnot(result$audit$independent_gain == 1, result$audit$guaranteed_gain == 1)
cat("PASS table gain stays finite when the benchmark-to-local error ratio is tiny\n")

# The exact regional sum is one regardless of where the small term appears.
for (estimates in list(c(1e16, 1, -1e16), c(1e100, 1e50, 1, -1e100, -1e50),
                       c(1e308, 1e308, 1, -1e308, -1e308))) {
  for (positions in list(seq_along(estimates), order(abs(estimates)), rev(seq_along(estimates)))) {
    result <- audit_table(data.frame(estimate = estimates[positions], se = 0.1), 1, 0.2, 0.6)
    expected_bounds <- 1 + c(-1, 1) * qnorm(0.975) * sqrt(length(estimates)) * 0.1
    stopifnot(result$interval$center == 1,
              isTRUE(all.equal(unlist(result$comparison[1, c("lower", "upper")], use.names = FALSE),
                               expected_bounds, tolerance = 1e-14)))
  }
}
cat("PASS regional sums preserve small signed totals across row orders\n")

# Two effectively independent estimates have precisions 1 / prior_variance
# locally and 1 / benchmark_variance from the benchmark.
prior_variance <- 2^-1074
fit <- fit_local(0, 0, matrix(prior_variance), matrix(1e308))
expected_gain <- (sqrt(prior_variance) / 1e-155)^2
for (radius in c(1e-320, 0.5)) {
  result <- benchmark_audit(fit, 1, 1e-155, 1, radius)
  stopifnot(abs(result$guaranteed_gain / expected_gain - 1) < 1e-12)
}
cat("PASS scalar gain preserves representable values across mixed covariance scales\n")
