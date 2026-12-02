# Matched design replicates when the available county estimates omit one domain.
run_review_acs <- function(data) {
  withheld <- which.min(data$size)
  retained <- setdiff(seq_along(data$y), withheld)
  m <- length(retained)
  prior_mean <- data$prior_mean[retained]
  prior_cov <- data$prior_cov[retained, retained, drop = FALSE]
  design_cov <- data$D[retained, retained, drop = FALSE]
  cross_cov <- data$c[retained]

  # Marginalize the held-out latent count under the stated joint Gaussian prior.
  # Its conditional residual is independent of the retained counts and sampling errors.
  regression <- drop(solve(prior_cov, data$prior_cov[retained, withheld]))
  omitted_weight <- data$w[withheld]
  intercept <- omitted_weight * (data$prior_mean[withheld] - sum(regression * prior_mean))
  missing_var <- data$prior_cov[withheld, withheld] -
    sum(regression * data$prior_cov[retained, withheld])
  weights <- data$w[retained] + omitted_weight * regression
  effective_benchmark <- data$z - intercept
  effective_se <- sqrt(data$s^2 + omitted_weight^2 * missing_var)
  shared_variance <- sum(cross_cov * solve(design_cov, cross_cov))
  design_overlap <- sqrt(shared_variance) / data$s
  effective_overlap <- sqrt(shared_variance) / effective_se
  stopifnot(missing_var > 0, 0 < effective_overlap, effective_overlap < design_overlap,
            design_overlap < 1)

  local <- fit_local(data$y[retained], prior_mean, prior_cov, design_cov)
  posterior <- update_benchmark(local, effective_benchmark, weights, effective_se, cross_cov)
  stopifnot(!posterior$duplicate)

  # Independent reference conditions the original three-dimensional model on
  # the available county estimates and full state total, without marginalizing first.
  H <- rbind(diag(length(data$y))[retained, , drop = FALSE], data$w)
  S <- rbind(cbind(design_cov, cross_cov), c(cross_cov, data$s^2))
  prior_to_data <- data$prior_cov %*% t(H)
  observed_cov <- H %*% prior_to_data + S
  update <- t(solve(observed_cov, t(prior_to_data)))
  mean <- data$prior_mean + drop(update %*% (c(data$y[retained], data$z) - H %*% data$prior_mean))
  cov <- data$prior_cov - update %*% t(prior_to_data)
  mean_gap <- max(abs(mean[retained] - posterior$mean))
  covariance_gap <- max(abs(cov[retained, retained] - posterior$cov))
  stopifnot(mean_gap < 1e-8, covariance_gap < 1e-8)
  # The state total with the retained counts also recovers the omitted direct
  # count by subtraction. Check that equivalence at the posterior level.
  complete <- local_fit(data)
  complete_mean_gap <- max(abs(mean - complete$mean))
  complete_covariance_gap <- max(abs(cov - complete$cov))
  stopifnot(complete_mean_gap < 1e-8, complete_covariance_gap < 1e-8)
  regional_H <- H[seq_len(m), , drop = FALSE]
  regional_cross <- data$prior_cov %*% t(regional_H)
  regional_cov <- data$prior_cov - regional_cross %*%
    solve(regional_H %*% regional_cross + design_cov, t(regional_cross))

  targets <- list(retained_total = rep(1, m), largest_retained_county = numeric(m))
  targets$largest_retained_county[which.max(data$size[retained])] <- 1
  output <- do.call(rbind, lapply(names(targets), function(id) {
    target <- targets[[id]]
    regional_variance <- sum(target * (local$cov %*% target))
    joint_variance <- sum(target * (posterior$cov %*% target))
    precision <- benchmark_audit(local, weights, effective_se, target, effective_overlap)
    budget <- robust_interval(local, effective_benchmark, weights, effective_se,
                              target, effective_overlap)
    known_gain <- 1 - joint_variance / regional_variance
    stopifnot(known_gain >= precision$guaranteed_gain - 1e-10,
              budget$sd >= sqrt(joint_variance) - 1e-10)
    data.frame(
      target = id, withheld_county = data$labels[withheld],
      retained_counties = paste(data$labels[retained], collapse = " + "),
      matched_replicates = data$reps,
      design_overlap = design_overlap,
      effective_overlap = effective_overlap,
      design_benchmark_se_people = data$unit_multiplier * data$s,
      withheld_prior_residual_sd_people = data$unit_multiplier * abs(omitted_weight) * sqrt(missing_var),
      effective_se_people = data$unit_multiplier * effective_se,
      conditional_mean_people = data$unit_multiplier * sum(target * posterior$mean),
      known_covariance_gain = known_gain,
      budget_gain_floor = precision$guaranteed_gain,
      budget_interval_width_people = data$unit_multiplier * (budget$upper - budget$lower),
      reference_mean_gap_people = mean_gap * data$unit_multiplier,
      reference_covariance_gap_people_squared = covariance_gap * data$unit_multiplier^2
    )
  }))
  omitted <- output[1L, ]
  omitted$target <- "withheld_county"
  omitted$conditional_mean_people <- data$unit_multiplier * mean[withheld]
  omitted$known_covariance_gain <- 1 - cov[withheld, withheld] / regional_cov[withheld, withheld]
  omitted$effective_overlap <- omitted$effective_se_people <- NA_real_
  omitted$budget_gain_floor <- omitted$budget_interval_width_people <- NA_real_
  omitted$reference_mean_gap_people <- complete_mean_gap * data$unit_multiplier
  omitted$reference_covariance_gap_people_squared <- complete_covariance_gap * data$unit_multiplier^2
  output <- rbind(output, omitted)
  stopifnot(omitted$known_covariance_gain > 0)
  roundtrip_csv(output, "review_acs_partial.csv")
  cat("PASS ACS partial partition against full Gaussian conditioning.\n")
  invisible(output)
}
