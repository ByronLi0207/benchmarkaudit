run_rank_example <- function() {
  # The first area and the last area have identical sampling errors.
  areas <- rbind(diag(80), c(1, rep(0, 79)))
  n <- nrow(areas)
  weights <- rep(1, n)
  deviations <- rbind(areas, colSums(areas))
  scale <- 4 / ncol(deviations)
  raw <- replicate_covariance(deviations, scale)
  local <- seq_len(n)
  raw_area <- raw[local, local]
  raw_rank <- qr(raw_area)$rank
  stopifnot(raw_rank == 80L, inherits(try(chol(raw_area), silent = TRUE), "try-error"))
  tab <- do.call(rbind, lapply(c(.01, .10, .25), function(shrinkage) {
    joint <- replicate_covariance(deviations, scale, shrinkage)
    D <- joint[local, local]
    cross <- joint[local, n + 1L]
    s <- sqrt(joint[n + 1L, n + 1L])
    overlap <- sqrt(sum(cross * solve(D, cross))) / s
    fit <- fit_local(numeric(n), numeric(n), diag(n), D)
    assumed <- robust_interval(fit, 0, weights, s, weights, overlap, nominal)
    physical <- robust_interval(fit, 0, weights, s, weights, 1, nominal)
    original_coverage <- function(interval) {
      a <- drop(crossprod(fit$gain, interval$local_target))
      b <- interval$benchmark_weight
      prior_error <- a + b * weights - weights
      sampled_error <- drop(crossprod(deviations, c(a, b)))
      true_sd <- sqrt(sum(prior_error^2) + scale * sum(sampled_error^2))
      2 * pnorm(interval$half_width / true_sd) - 1
    }
    stopifnot(identical(diag(joint), diag(raw)),
              qr(D)$rank == n, 0 < overlap, overlap < 1)
    data.frame(areas = n, replicates = ncol(deviations), raw_rank = raw_rank,
               working_rank = qr(D)$rank, shrinkage = shrinkage,
               raw_overlap_by_exact_additivity = 1, working_overlap = overlap,
               working_interval_width = 2 * assumed$half_width,
               physical_budget_width = 2 * physical$half_width,
               working_interval_coverage_under_raw_design = original_coverage(assumed),
               physical_budget_coverage_under_raw_design = original_coverage(physical))
  }))
  stopifnot(all(diff(tab$working_overlap) < 0))
  roundtrip_csv(tab, "review_rank_deficiency.csv")
  cat("PASS 81-area joint shrinkage and raw-design coverage sensitivity.\n")
}
