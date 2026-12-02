# Minimize the closed perspective of the two sampling-error penalties.
affine_perspective <- function(local, prior_factor, weights, benchmark_se, target, radius) {
  n <- length(target)
  identity <- diag(n)
  design_factor <- local$design_factor
  prior_precision <- forwardsolve(t(prior_factor), identity)
  design_precision <- forwardsolve(t(design_factor), identity)
  pivot <- which.max(abs(weights))
  anchor <- weights[pivot]
  # Strip off a parallel component before changing coordinates. Otherwise
  # rounding a nearly exact regression coefficient can erase a small contrast.
  contrast <- if (anchor == 0) target else vapply(seq_len(n), function(i) {
    compensated_dot(c(target[i], -target[pivot]), c(anchor, weights[i])) / anchor
  }, numeric(1))
  candidate <- function(p) {
    local_denominator <- radius + (1 - radius) * (1 - p)
    benchmark_denominator <- radius + (1 - radius) * p
    local_precision_multiplier <- sqrt((1 - p) / local_denominator)
    precision <- qr(rbind(prior_precision, local_precision_multiplier * design_precision),
                    LAPACK = TRUE)
    root <- backsolve(qr.R(precision), identity)[order(precision$pivot), , drop = FALSE]
    target_coordinates <- drop(crossprod(root, target))
    benchmark_coordinates <- drop(crossprod(root, weights))
    benchmark_norm <- norm2(benchmark_coordinates)
    if (benchmark_norm > 0) {
      direction <- benchmark_coordinates / benchmark_norm
      projection <- compensated_dot(target_coordinates, direction)
    }
    if (p == 0 || benchmark_norm == 0) {
      b <- 0
      residual <- target_coordinates
    } else {
      noise_sd <- benchmark_se * sqrt(benchmark_denominator)
      innovation_sd <- norm2(c(noise_sd, sqrt(p) * benchmark_norm))
      b <- (p * (benchmark_norm / innovation_sd)) * (projection / innovation_sd)
      contrast_coordinates <- drop(crossprod(root, contrast))
      orthogonal <- contrast_coordinates - inner(contrast_coordinates, direction) * direction
      residual <- orthogonal + (noise_sd / innovation_sd)^2 * projection * direction
    }
    posterior_loading <- drop(root %*% residual)
    design_projection <- drop(design_precision %*% posterior_loading)
    a <- ((1 - p) / local_denominator) * drop(crossprod(design_precision, design_projection))
    # Compare the two terms of the profiled derivative after rescaling,
    # without dividing the target projection by a near-zero benchmark SE.
    design_norm <- norm2(design_projection)
    slope <- if (benchmark_norm == 0) {
      design_norm
    } else if (p == 0) {
      scale <- max(benchmark_norm, benchmark_se)
      design_norm * (benchmark_se / scale) * benchmark_denominator -
        local_denominator * abs(projection) * (benchmark_norm / scale)
    } else {
      scale <- max(innovation_sd, benchmark_norm)
      design_norm * (innovation_sd / scale) -
        local_denominator * abs(projection) * (benchmark_se / innovation_sd) * (benchmark_norm / scale)
    }
    list(a = a, b = b, slope = slope, p = p, posterior_loading = posterior_loading)
  }

  if (radius == 0) {
    fit <- candidate(.5)
    fit$p <- NA_real_
    fit$x <- numeric(n)
    return(fit)
  }

  left <- candidate(0)
  right <- candidate(1)
  fit <- if (left$slope >= 0) {
    left
  } else if (right$slope <= 0) {
    right
  } else {
    p <- stats::uniroot(function(p) candidate(p)$slope, c(0, 1),
                        f.lower = left$slope, f.upper = right$slope,
                        tol = 8 * .Machine$double.eps)$root
    candidate(p)
  }
  a_design <- drop(design_factor %*% fit$a)
  a_norm <- norm2(a_design)
  if (fit$b == 0) {
    # Choose a covariance that makes the unused benchmark's gradient zero.
    fit$x <- numeric(n)
    if (a_norm > 0) {
      direction <- a_design / a_norm
      fit$x <- direction * (inner(direction, design_factor %*% weights) / benchmark_se)
    }
  } else if (a_norm == 0) {
    # Choose a covariance that makes the unused area weights' gradient zero.
    fit$x <- (drop(forwardsolve(t(design_factor), fit$posterior_loading)) / fit$b) / benchmark_se
  } else {
    fit$x <- (sign(fit$b) * radius) * (a_design / a_norm)
  }
  overlap <- norm2(fit$x)
  if (overlap > radius) fit$x <- (fit$x / overlap) * radius
  fit
}

full_affine_interval <- function(local, benchmark, weights, benchmark_se, target,
                                 radius, level = 0.95) {
  local <- current_local_fit(local)
  area_names <- audit_inputs(local, weights, benchmark_se, target, radius)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(level, "level", 1L)
  if (level <= 0 || level >= 1) {
    stop("level must be strictly between zero and one", call. = FALSE)
  }

  # Work in dimensionless benchmark units, so common rescalings are harmless.
  scale <- binary_unit(max(benchmark_se, abs(weights)))
  w <- weights / scale
  s <- benchmark_se / scale
  if (s == 0) stop("the benchmark standard error is too small relative to its weights", call. = FALSE)
  prior_factor <- chol(local$prior_cov)
  fit <- affine_perspective(local, prior_factor, w, s, target, radius)
  a <- fit$a
  k <- fit$b
  benchmark_weight <- k / scale
  # The normal equations give T(t - a - kw) directly from the profiled
  # loading. Use it for the prior coefficient to avoid subtracting fitted
  # weights from the target or subtracting a large prior mean from the data.
  prior_coordinates <- forwardsolve(t(prior_factor), fit$posterior_loading)
  prior_weight <- backsolve(prior_factor, prior_coordinates)
  scaled_benchmark <- benchmark / scale
  center_weight <- k
  if (!is.finite(scaled_benchmark)) {
    scaled_benchmark <- benchmark
    center_weight <- benchmark_weight
  }
  center <- compensated_dot(c(prior_weight, a, center_weight), c(local$prior_mean, local$y, scaled_benchmark))

  prior_sd <- norm2(prior_coordinates)
  local_sd <- norm2(local$design_factor %*% a)
  benchmark_sd <- abs(k * s)
  sd <- norm2(c(prior_sd, local_sd + radius * benchmark_sd,
                sqrt((1 - radius) * (1 + radius)) * benchmark_sd))
  half_width <- central_normal_cutoff(level) * sd
  variance <- sd^2
  worst_cross_cov <- encode_cross_covariance(local, weights, benchmark_se, fit$x)
  names(a) <- names(worst_cross_cov) <- area_names
  list(center = center, lower = center - half_width, upper = center + half_width,
       sd = sd, variance = variance, half_width = half_width, level = level,
       area_weights = a, benchmark_weight = benchmark_weight,
       worst_cross_cov = worst_cross_cov, perspective = fit$p)
}
