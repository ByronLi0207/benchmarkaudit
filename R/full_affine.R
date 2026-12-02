# Minimize the closed perspective of the two sampling-error penalties.
affine_perspective <- function(local, prior_factor, weights, benchmark_se, target, radius) {
  n <- length(target)
  identity <- diag(n)
  design_factor <- local$design_factor
  prior_precision <- forwardsolve(t(prior_factor), identity)
  design_precision <- forwardsolve(t(design_factor), identity)
  candidate <- function(p) {
    local_denominator <- radius + (1 - radius) * (1 - p)
    benchmark_denominator <- radius + (1 - radius) * p
    local_precision_multiplier <- sqrt((1 - p) / local_denominator)
    precision <- qr(rbind(prior_precision, local_precision_multiplier * design_precision),
                    LAPACK = TRUE)
    root <- backsolve(qr.R(precision), identity)[order(precision$pivot), , drop = FALSE]
    target_coordinates <- drop(crossprod(root, target))
    benchmark_coordinates <- drop(crossprod(root, weights))
    innovation_sd <- norm2(c(benchmark_se * sqrt(benchmark_denominator),
                             sqrt(p) * benchmark_coordinates))
    projection <- inner(target_coordinates, benchmark_coordinates / innovation_sd)
    b <- if (p == 0) 0 else (p / innovation_sd) * projection
    residual <- target_coordinates - b * benchmark_coordinates
    design_projection <- drop(design_precision %*% (root %*% residual))
    a <- ((1 - p) / local_denominator) * drop(crossprod(design_precision, design_projection))
    # The sign equals the sign of the profiled derivative without squaring.
    slope <- norm2(design_projection) -
      local_denominator * abs((benchmark_se / innovation_sd) * projection)
    list(a = a, b = b, slope = slope, p = p)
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
  if (fit$p == 0) {
    # Choose a covariance that makes the unused benchmark's gradient zero.
    a_design <- drop(design_factor %*% fit$a)
    direction <- a_design / norm2(a_design)
    fit$x <- direction * (inner(direction, design_factor %*% weights) / benchmark_se)
  } else if (fit$p == 1) {
    # Choose a covariance that makes the unused area weights' gradient zero.
    prior_residual <- drop(local$prior_cov %*% (target - fit$b * weights))
    fit$x <- (drop(forwardsolve(t(design_factor), prior_residual)) / fit$b) / benchmark_se
  } else {
    a_design <- drop(design_factor %*% fit$a)
    fit$x <- (sign(fit$b) * radius) * (a_design / norm2(a_design))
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
  scale <- max(benchmark_se, abs(weights))
  w <- weights / scale
  s <- benchmark_se / scale
  if (s == 0) stop("the benchmark standard error is too small relative to its weights", call. = FALSE)
  prior_factor <- chol(local$prior_cov)
  fit <- affine_perspective(local, prior_factor, w, s, target, radius)
  a <- fit$a
  k <- fit$b
  benchmark_weight <- k / scale
  benchmark_shift <- benchmark_weight * benchmark - inner(k * w, local$prior_mean)
  center <- inner(target, local$prior_mean) + inner(a, local$y - local$prior_mean) +
    benchmark_shift

  prior_sd <- norm2(prior_factor %*% (a + k * w - target))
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
