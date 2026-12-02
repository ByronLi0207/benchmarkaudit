# Affine estimators and independent error/conditioning references.

methods_order <- c("direct", "regional", "independent", "oracle", "robust")
nominal <- .95
critical <- qnorm((1 + nominal) / 2)

interval_spec <- function(a, b, variance) {
  list(a = a, b = b, half_width = critical * sqrt(max(0, variance)))
}

duplicate_design <- function(data, cross) {
  implied <- drop(data$D %*% data$w)
  scale <- max(abs(c(implied, data$s^2)))
  max(abs(c(cross - implied, data$s^2 - sum(implied * data$w)))) <=
    32 * .Machine$double.eps * scale
}

block_reference <- function(data, cross, benchmark = data$z) {
  H <- rbind(diag(length(data$y)), data$w)
  S <- rbind(cbind(data$D, cross), c(cross, data$s^2))
  C <- data$prior_cov %*% t(H)
  G <- t(solve(H %*% C + S, t(C)))
  list(gain = G, mean = data$prior_mean + drop(G %*% (c(data$y, benchmark) - H %*% data$prior_mean)),
       cov = data$prior_cov - G %*% t(C))
}

posterior_interval <- function(data, local, target, cross, benchmark = sum(data$w * data$y)) {
  fit <- update_benchmark(local, benchmark, data$w, data$s, cross)
  variance <- sum(target * (fit$cov %*% target))
  if (fit$duplicate) {
    return(list(spec = interval_spec(drop(crossprod(local$gain, target)), 0, variance),
                mean = fit$mean, variance = variance, reference_error = 0))
  }
  oracle <- block_reference(data, cross, benchmark)
  coefficients <- drop(crossprod(oracle$gain, target))
  n <- length(target)
  reference_error <- max(abs(c(fit$mean - oracle$mean, fit$cov - oracle$cov))) /
    max(1, abs(c(oracle$mean, oracle$cov)))
  list(spec = interval_spec(coefficients[seq_len(n)], coefficients[n + 1L], variance),
       mean = fit$mean, variance = variance, reference_error = reference_error)
}

prepare_target <- function(data, local, target) {
  covariance_zero <- numeric(length(target))
  independent <- posterior_interval(data, local, target, covariance_zero)
  Vt <- drop(local$cov %*% target)
  alpha <- sum(Vt * data$w)
  cancel <- unit_vector(drop(forwardsolve(design_factor(data$D), Vt)))
  if (alpha < 0) cancel <- -cancel
  worst_independent <- cancel
  independent_loading <- drop(crossprod(design_factor(data$D), independent$spec$a))
  if (independent$spec$b != 0 && any(independent_loading != 0)) {
    worst_independent <- sign(independent$spec$b) * unit_vector(independent_loading)
  }
  regional <- interval_spec(drop(crossprod(local$gain, target)), 0, sum(target * Vt))
  direct <- interval_spec(target, 0, sum(target * (data$D %*% target)))
  list(direct = direct, regional = regional, independent = independent$spec,
       directions = list(cancellation = cancel, opposite = -cancel,
                         "independence-worst" = worst_independent))
}

affine_error <- function(data, target, spec, cross, theta_fixed = NULL) {
  offset <- spec$a + spec$b * data$w - target
  design_var <- sum(spec$a * (data$D %*% spec$a)) + spec$b^2 * data$s^2 +
    2 * spec$b * sum(spec$a * cross)
  if (is.null(theta_fixed)) {
    variance <- max(0, design_var + sum(offset * (data$prior_cov %*% offset)))
    bias <- 0
  } else {
    variance <- max(0, design_var)
    bias <- sum(offset * (theta_fixed - data$prior_mean))
  }
  list(var = variance, bias = bias, offset = offset)
}

normal_coverage <- function(half_width, variance, bias = 0) {
  if (variance == 0) return(as.numeric(abs(bias) <= half_width))
  sd <- sqrt(variance)
  pnorm((half_width - bias) / sd) - pnorm((-half_width - bias) / sd)
}

simulate_draws <- function(data, n) {
  d <- length(data$y)
  list(latent = t(chol(data$prior_cov)) %*% matrix(rnorm(d * n), d),
       white = matrix(rnorm(d * n), d),
       fresh = rnorm(n), n = n)
}

simulation_indicators <- function(data, target, specs, draws, direction, radius, theta_fixed = NULL) {
  radius <- encoded_radius(radius)
  noise_b <- data$s * (radius * drop(crossprod(direction, draws$white)) +
                          sqrt(max(0, (1 - radius) * (1 + radius))) * draws$fresh)
  noise_y <- design_factor(data$D) %*% draws$white
  vapply(specs, function(spec) {
    offset <- spec$a + spec$b * data$w - target
    latent_part <- if (is.null(theta_fixed)) {
      drop(crossprod(offset, draws$latent))
    } else {
      sum(offset * (theta_fixed - data$prior_mean))
    }
    err <- drop(crossprod(spec$a, noise_y)) + spec$b * noise_b + latent_part
    abs(err) <= spec$half_width + 64 * .Machine$double.eps
  }, logical(draws$n))
}

eval_scenario <- function(data, local, target, setup, audit, robust, radius, direction,
                          draws = NULL) {
  cross <- covariance_at(data, direction, radius)
  oracle <- posterior_interval(data, local, target, cross)
  robust_spec <- interval_spec(drop(crossprod(local$gain, target - robust$benchmark_weight * data$w)),
                               robust$benchmark_weight, robust$sd^2)
  specs <- list(direct = setup$direct, regional = setup$regional,
                independent = setup$independent, oracle = oracle$spec, robust = robust_spec)
  intervals <- lapply(specs, function(spec) {
    error <- affine_error(data, target, spec, cross)
    coverage <- normal_coverage(spec$half_width, error$var)
    # These scenarios encode even unit radius inside the positive-definite
    # design set. With a proper prior and nonzero target the error is random.
    list(coverage = coverage, analyticCoverage = coverage, analyticCertain = FALSE,
         length = 2 * data$unit_multiplier * spec$half_width)
  })
  worst <- affine_error(data, target, robust_spec, robust$worst_cross_cov)
  intervals$robust$minCoverage <- normal_coverage(robust_spec$half_width, worst$var)
  intervals$robust$lower <- robust$lower * data$unit_multiplier
  intervals$robust$upper <- robust$upper * data$unit_multiplier
  if (!is.null(draws)) {
    hits <- simulation_indicators(data, target, specs, draws, direction, radius)
    for (method in methods_order) {
      p <- mean(hits[, method])
      contrast <- as.numeric(hits[, method]) - as.numeric(hits[, "robust"])
      intervals[[method]]$simCoverage <- p
      intervals[[method]]$mcse <- sqrt(p * (1 - p) / draws$n)
      intervals[[method]]$pairedDifference <- mean(contrast)
      intervals[[method]]$pairedMcse <- sd(contrast) / sqrt(draws$n)
    }
  }
  witness <- update_benchmark(local, sum(data$w * data$y), data$w, data$s, audit$worst_cross_cov)
  witness_gain <- 1 - sum(target * (witness$cov %*% target)) / audit$local_variance
  list(intervals = intervals, specs = specs,
       oracle_gain = 1 - oracle$variance / audit$local_variance,
       oracle_reference_error = oracle$reference_error,
       witness_gap = abs(witness_gain - audit$guaranteed_gain))
}
