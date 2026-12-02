# Independent validation models for the review comparisons.

check_full_affine <- function() {
  scalar <- list(D = matrix(1), prior_cov = matrix(2), w = 1, s = 1)
  for (radius in c(0, .4, 1)) {
    fit <- full_affine_fit(scalar, 1, radius)
    expected <- 1 / (.5 + 2 / (1 + radius))
    stopifnot(abs(fit$variance - expected) < 1e-10, fit$dual_gap < 1e-10)
  }

  # The benchmark-only subgradient criterion must include benchmark-only optima.
  precise <- list(D = diag(c(2, 3)), prior_cov = diag(c(1, 4)), w = c(1, 1), s = .5)
  benchmark <- full_affine_fit(precise, c(1, 1), .9)
  stopifnot(benchmark$perspective == 1, all(benchmark$a == 0),
            abs(benchmark$variance - 1 / (1 / 5 + 1 / .25)) < 1e-10)

  # Compare a two-area optimum with an independent, explicit block reference
  # and numerical minimization of the original objective in all coefficients.
  d <- list(D = matrix(c(2, .4, .4, 1), 2), prior_cov = matrix(c(3, .7, .7, 2), 2),
            w = c(.8, .35), s = .8)
  target <- c(1, 0)
  radius <- .35
  fit <- full_affine_fit(d, target, radius)
  f <- function(v) review_worst_variance(d, target, v[1:2], v[3], radius)
  optimizer <- optim(c(0, 0, 0), f, method = "BFGS", control = list(reltol = 1e-12))
  stopifnot(optimizer$convergence == 0, abs(fit$variance - optimizer$value) < 1e-8,
            fit$dual_gap < 1e-9)
  invisible(TRUE)
}


review_worst_variance <- function(data, target, area_weight, benchmark_weight, radius) {
  offset <- area_weight + benchmark_weight * data$w - target
  q <- sqrt(drop(crossprod(area_weight, data$D %*% area_weight)))
  u <- data$s * abs(benchmark_weight)
  drop(crossprod(offset, data$prior_cov %*% offset)) + (q + radius * u)^2 +
    (1 - radius) * (1 + radius) * u^2
}

review_posterior_reference <- function(data, target, cross) {
  n <- length(target)
  design <- rbind(cbind(data$D, cross), c(cross, data$s^2))
  load <- rbind(diag(n), data$w)
  covariance <- load %*% data$prior_cov %*% t(load) + design
  rhs <- drop(load %*% data$prior_cov %*% target)
  spectrum <- eigen(covariance, symmetric = TRUE)
  keep <- spectrum$values > max(spectrum$values) * 64 * .Machine$double.eps
  # Degeneracy can arise only from a deterministic relation among observations.
  # The discarded directions have zero covariance with the target.
  stopifnot(all(abs(crossprod(spectrum$vectors[, !keep, drop = FALSE], rhs)) <=
                  1e-10 * max(abs(rhs))))
  span <- spectrum$vectors[, keep, drop = FALSE]
  coef <- drop(span %*% (crossprod(span, rhs) / spectrum$values[keep]))
  offset <- drop(crossprod(load, coef)) - target
  error_variance <- drop(crossprod(coef, design %*% coef)) +
    drop(crossprod(offset, data$prior_cov %*% offset))
  list(a = coef[seq_len(n)], b = coef[n + 1L], variance = error_variance)
}

full_affine_fit <- function(data, target, radius) {
  n <- length(target)
  stopifnot(length(data$w) == n, is.finite(radius), radius >= 0, radius <= 1)
  if (radius == 0) {
    comparison <- review_posterior_reference(data, target, numeric(n))
    return(c(comparison, list(dual_gap = 0, perspective = NA_real_,
                              least_favorable_cross_cov = numeric(n))))
  }

  # Write the support penalty as a closed perspective of two quadratic forms.
  D_factor <- chol(data$D)
  D_precision <- chol2inv(D_factor)
  T_precision <- chol2inv(chol(data$prior_cov))
  spectrum <- function(p) {
    a_denominator <- radius + (1 - radius) * (1 - p)
    b_denominator <- radius + (1 - radius) * p
    a_precision <- (1 - p) / a_denominator
    V <- chol2inv(chol(T_precision + a_precision * D_precision))
    Vw <- drop(V %*% data$w)
    scaled_b <- sum(target * Vw) /
      (data$s^2 * b_denominator + p * sum(data$w * Vw))
    benchmark_weight <- p * scaled_b
    projection <- drop(V %*% (target - benchmark_weight * data$w)) / a_denominator
    a <- (1 - p) * drop(D_precision %*% projection)
    q_scaled <- sqrt(sum(forwardsolve(t(D_factor), projection)^2))
    derivative <- radius * (q_scaled^2 - (data$s * scaled_b)^2)
    list(a = a, b = benchmark_weight, derivative = derivative)
  }
  left <- spectrum(0)
  right <- spectrum(1)
  if (left$derivative >= 0) {
    p <- 0
    fit <- left
    # Select an admissible covariance that sets the benchmark derivative to zero.
    Da <- drop(data$D %*% fit$a)
    projection <- sum(data$w * (data$prior_cov %*% (target - fit$a)))
    cross <- Da * projection / sum(fit$a * Da)
  } else if (right$derivative <= 0) {
    p <- 1
    fit <- right
    cross <- drop(data$prior_cov %*% (target - fit$b * data$w)) / fit$b
  } else {
    p <- stats::uniroot(function(p) spectrum(p)$derivative, c(0, 1),
                        f.lower = left$derivative, f.upper = right$derivative,
                        tol = 1e-13)$root
    fit <- spectrum(p)
    Da <- drop(data$D %*% fit$a)
    cross <- sign(fit$b) * radius * data$s * Da / sqrt(sum(fit$a * Da))
  }

  overlap <- sqrt(sum(forwardsolve(t(D_factor), cross / data$s)^2))
  stopifnot(overlap <= radius + 5e-11)
  # At extreme correlations, roundoff may put a boundary witness just outside.
  if (overlap > radius) cross <- cross * radius / overlap
  upper <- review_worst_variance(data, target, fit$a, fit$b, radius)
  lower <- review_posterior_reference(data, target, cross)$variance
  gap <- abs(upper - lower)
  stopifnot(gap <= 5e-10 * max(upper, lower))
  list(a = fit$a, b = fit$b, variance = upper, dual_gap = gap, perspective = p,
       least_favorable_cross_cov = cross)
}

review_method_set <- function(data, target, radius, cross) {
  fit <- local_fit(data)
  one <- robust_interval(fit, data$z, data$w, data$s, target, radius, nominal)
  full <- full_affine_fit(data, target, radius)
  independent <- review_posterior_reference(data, target, numeric(length(target)))
  oracle <- review_posterior_reference(data, target, cross)
  Vw <- drop(data$prior_cov %*% data$w)
  benchmark_weight <- sum(target * Vw) / (data$s^2 + sum(data$w * Vw))
  benchmark_variance <- review_worst_variance(
    data, target, numeric(length(target)), benchmark_weight, radius
  )
  direct <- interval_spec(target, 0, sum(target * (data$D %*% target)))
  if (all(target == data$w)) {
    direct_benchmark <- list(benchmark_direct = interval_spec(numeric(length(target)), 1, data$s^2))
  } else {
    direct_benchmark <- list()
  }
  methods <- c(list(
    direct = direct,
    regional = interval_spec(drop(crossprod(fit$gain, target)), 0, sum(target * (fit$cov %*% target))),
    benchmark_only = interval_spec(numeric(length(target)), benchmark_weight, benchmark_variance)
  ), direct_benchmark, list(
    independent = interval_spec(independent$a, independent$b, independent$variance),
    oracle = interval_spec(oracle$a, oracle$b, oracle$variance),
    restricted = interval_spec(drop(crossprod(fit$gain, target - one$benchmark_weight * data$w)),
                               one$benchmark_weight, one$sd^2),
    full_affine = interval_spec(full$a, full$b, full$variance)
  ))
  stopifnot(methods$full_affine$half_width <=
              min(methods$regional$half_width, methods$benchmark_only$half_width,
                  methods$restricted$half_width) * (1 + 1e-10))
  list(methods = methods, gap = full$dual_gap, perspective = full$perspective)
}

review_coverage_rows <- function(methods, truth, target, radius, direction, draws, seed,
                                 fixed = NULL) {
  cross <- covariance_at(truth, direction, radius)
  hits <- simulation_indicators(truth, target, methods, draws, direction, radius, fixed)
  do.call(rbind, lapply(names(methods), function(method) {
    spec <- methods[[method]]
    err <- affine_error(truth, target, spec, cross, fixed)
    probability <- mean(hits[, method])
    paired <- as.numeric(hits[, method]) - as.numeric(hits[, "restricted"])
    data.frame(method = method, benchmark_weight = spec$b,
               width_people = 2 * spec$half_width * truth$unit_multiplier,
               bias_people = err$bias * truth$unit_multiplier,
               analytic_coverage = normal_coverage(spec$half_width, err$var, err$bias),
               simulated_coverage = probability,
               coverage_mcse = sqrt(probability * (1 - probability) / draws$n),
               paired_difference_vs_restricted = mean(paired),
               paired_mcse_vs_restricted = sd(paired) / sqrt(draws$n),
               replicates = draws$n, seed = seed)
  }))
}

review_design <- function(data, correlation, prior_sd_multiplier) {
  modified <- data
  area_se <- sqrt(diag(data$D))
  modified$D <- (1 - correlation) * diag(diag(data$D)) + correlation * tcrossprod(area_se)
  modified$prior_cov <- prior_sd_multiplier^2 * data$prior_cov
  modified
}

run_review_comparisons <- function(cchs, seed, repetitions) {
  check_full_affine()
  radius <- .95
  scenarios <- list(default = c(correlation = 0, prior_sd_multiplier = 1),
                    correlated_tighter_prior = c(correlation = .20, prior_sd_multiplier = .5))
  outputs <- list()
  certificates <- list()
  for (id in names(scenarios)) {
    case <- scenarios[[id]]
    truth <- review_design(cchs, case[["correlation"]], case[["prior_sd_multiplier"]])
    set.seed(seed)
    draws <- simulate_draws(truth, repetitions)
    for (target_id in names(truth$targets)) {
      target <- truth$targets[[target_id]]$vector
      direction <- prepare_target(truth, local_fit(truth), target)$directions$cancellation
      cross <- covariance_at(truth, direction, radius)
      comparison <- review_method_set(truth, target, radius, cross)
      cases <- review_coverage_rows(comparison$methods, truth, target, radius, direction,
                                    draws, seed)
      cases$width_saving_vs_regional <- 1 - cases$width_people /
        cases$width_people[cases$method == "regional"]
      cases$fixed_rule_minimum_prior_coverage <- vapply(comparison$methods, function(spec) {
        worst <- review_worst_variance(truth, target, spec$a, spec$b, radius)
        normal_coverage(spec$half_width, worst)
      }, numeric(1))
      key <- paste(id, target_id)
      outputs[[key]] <- cbind(
        scenario = id, target = target_id, radius = radius,
        area_error_correlation = case[["correlation"]],
        prior_sd_multiplier = case[["prior_sd_multiplier"]],
        truth = "prior_predictive", direction = "matched_cancellation", cases
      )
      certificates[[key]] <- data.frame(
        scenario = id, target = target_id,
        perspective_parameter = comparison$perspective,
        certified_gap_people_squared = comparison$gap * truth$unit_multiplier^2
      )
    }
  }

  # Hold the true survey law fixed while changing only the fitted design covariance.
  truth <- review_design(cchs, .20, 1)
  diagonal <- review_design(cchs, 0, 1)
  matched_diagonal_fit <- list(diagonal = diagonal, correlated = truth)
  fixed_thetas <- list(prior_predictive = NULL,
                       common_plus_6pp = truth$prior_mean + .06 * truth$size)
  set.seed(seed)
  draws <- simulate_draws(truth, repetitions)
  stress <- list()
  for (target_id in names(truth$targets)) {
    target <- truth$targets[[target_id]]$vector
    direction <- prepare_target(diagonal, local_fit(diagonal), target)$directions$cancellation
    for (fitted in names(matched_diagonal_fit)) {
      working <- matched_diagonal_fit[[fitted]]
      cross <- covariance_at(working, direction, radius)
      case <- review_method_set(working, target, radius, cross)$methods
      case$oracle <- NULL
      for (truth_id in names(fixed_thetas)) {
        stress[[paste(target_id, fitted, truth_id)]] <- cbind(
          target = target_id, radius = radius, true_area_error_correlation = .20,
          working_area_error_correlation = if (fitted == "diagonal") 0 else .20,
          direction = "diagonal_fit_cancellation_mapped_to_true_cholesky", truth = truth_id,
          review_coverage_rows(case, truth, target, radius, direction, draws, seed,
                               fixed_thetas[[truth_id]])
        )
      }
    }
  }

  comparison <- do.call(rbind, outputs)
  certificates <- do.call(rbind, certificates)
  stress <- do.call(rbind, stress)
  all_rows <- rbind(comparison[c("analytic_coverage", "simulated_coverage", "coverage_mcse")],
                    stress[c("analytic_coverage", "simulated_coverage", "coverage_mcse")])
  full_coverage <- comparison$fixed_rule_minimum_prior_coverage[comparison$method == "full_affine"]
  errors <- abs(all_rows$simulated_coverage - all_rows$analytic_coverage)
  stopifnot(all(errors <= 5 * all_rows$coverage_mcse + .0005),
            all(abs(full_coverage - nominal) < 1e-9))
  write.csv(comparison, "validation/review_comparisons.csv", row.names = FALSE)
  write.csv(stress, "validation/review_covariance_stress.csv", row.names = FALSE)
  write.csv(certificates, "validation/review_affine_certificates.csv", row.names = FALSE)

  base <- subset(comparison, scenario == "default" & target == "total")
  tight <- subset(comparison, scenario == "correlated_tighter_prior" & target == "total")
  mismatched <- subset(stress, target == "total" & method == "restricted" &
                          truth == "prior_predictive" & working_area_error_correlation == 0)
  checks <- c(
    "Full-affine checks passed for an analytic scalar model, a benchmark-only endpoint, and independent two-area BFGS.",
    sprintf("Matched simulations use %d draws per scenario and common draws across methods, seed %d.",
            repetitions, seed),
    sprintf("Default aggregate widths in people: restricted %.3f; full affine %.3f.",
            base$width_people[base$method == "restricted"], base$width_people[base$method == "full_affine"]),
    sprintf("Correlated half-prior-SD aggregate width savings: benchmark-only %.6f; restricted %.6f.",
            tight$width_saving_vs_regional[tight$method == "benchmark_only"],
            tight$width_saving_vs_regional[tight$method == "restricted"]),
    sprintf("True .20 versus fitted diagonal covariance, default-prior aggregate: restricted coverage %.8f.",
            mismatched$analytic_coverage),
    sprintf("Maximum affine upper/lower certificate gap in people squared: %.8g.",
            max(certificates$certified_gap_people_squared)),
    sprintf("Maximum analytic-versus-simulated coverage difference: %.8g.", max(errors)),
    "Worst-case prior-predictive coverage of all four matched full-affine intervals equals nominal."
  )
  writeLines(checks, "validation/review_checks.txt")
  invisible(list(
    restrictedWidth = base$width_people[base$method == "restricted"],
    affineWidth = base$width_people[base$method == "full_affine"],
    wrongCovarianceCoverage = mismatched$analytic_coverage,
    areaErrorCorrelation = mismatched$true_area_error_correlation
  ))
}
