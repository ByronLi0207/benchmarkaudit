if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

test_radius_widths <- function() {
  radii <- c(0, 0.25, 0.5, 0.75, 1)
  level <- 0.90
  for (direct_se in c(50, 2.4e-162)) {
    benchmark_se <- 0.8 * direct_se
    regions <- data.frame(estimate = 2050, se = direct_se)
    result <- audit_table(regions, 2075, benchmark_se, radius = 1, level = level)
    printed <- capture.output(print(result))
    heading <- match("Modeled interval width by overlap radius (input units)", printed)
    stopifnot(!is.na(heading))
    table <- utils::read.table(text = printed[heading + seq_len(6L)], header = TRUE)

    # Minimize the variance of a convex combination at each upper correlation bound.
    relative_se <- benchmark_se / direct_se
    covariance <- radii * relative_se
    weight <- pmin(1, (1 - covariance) / (1 + relative_se^2 - 2 * covariance))
    expected_sd_ratio <- sqrt((1 - weight)^2 + (weight * relative_se)^2 +
                                2 * weight * (1 - weight) * covariance)
    expected_width <- (2 * qnorm((1 + level) / 2) * expected_sd_ratio) * direct_se
    stopifnot(identical(names(table), c("radius", "width")),
              identical(table$radius, radii),
              all(abs(table$width / expected_width - 1) < 1e-6),
              identical(audit_table(regions, 2075, benchmark_se, level = level), result))
  }
}

test_radius_widths()
cat("PASS table prints modeled interval widths across five overlap radii\n")
