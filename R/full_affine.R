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
  anchor_weight <- if (anchor == 0) 0 else target[pivot] / anchor
  anchor_loading <- if (is.finite(anchor_weight) && anchor_weight != 0 &&
                        norm2(contrast) <= sqrt(.Machine$double.eps) * norm2(target)) {
    benchmark_residual(target, weights, anchor_weight)
  }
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
      projection_scale <- p * (benchmark_norm / innovation_sd)
      noise_share <- noise_sd / innovation_sd
      b <- projection_scale * (projection / innovation_sd)
      if (!is.null(anchor_loading) && noise_share < .5) {
        anchor_coordinates <- drop(crossprod(root, anchor_loading))
        correction <- projection_scale * (inner(anchor_coordinates, direction) / innovation_sd)
        b <- anchor_weight + (correction - noise_share^2 * anchor_weight)
      }
      contrast_coordinates <- drop(crossprod(root, contrast))
      orthogonal <- contrast_coordinates - inner(contrast_coordinates, direction) * direction
      residual <- orthogonal + noise_share^2 * projection * direction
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

# For a fixed representable benchmark weight, minimize the affine risk over
# area weights. The same perspective reduces this to a bracketed scalar root.
affine_refit_areas <- function(local, prior_factor, loading, benchmark_sd, radius) {
  if (benchmark_sd == 0 || radius == 0) {
    return(list(a = drop(crossprod(local$gain, loading)), p = if (radius == 0) NA_real_ else 0))
  }
  identity <- diag(length(loading))
  prior_precision <- forwardsolve(t(prior_factor), identity)
  design_precision <- forwardsolve(t(local$design_factor), identity)
  profile <- function(p) {
    denominator <- radius + (1 - radius) * (1 - p)
    precision_weight <- (1 - p) / denominator
    factor <- qr(rbind(prior_precision, sqrt(precision_weight) * design_precision), LAPACK = TRUE)
    root <- backsolve(qr.R(factor), identity)[order(factor$pivot), , drop = FALSE]
    design_projection <- drop(design_precision %*% (root %*% crossprod(root, loading)))
    list(a = precision_weight * drop(crossprod(design_precision, design_projection)),
         slope = p * norm2(design_projection) - denominator * benchmark_sd)
  }
  upper <- profile(1)
  p <- if (upper$slope <= 0) 1 else
    stats::uniroot(function(p) profile(p)$slope, c(0, 1), tol = 8 * .Machine$double.eps)$root
  list(a = profile(p)$a, p = p)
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
  risk_sd <- function(prior_sd, local_sd, benchmark_sd) {
    norm2(c(prior_sd, local_sd + radius * benchmark_sd,
            sqrt((1 - radius) * (1 + radius)) * benchmark_sd))
  }
  actual_rule <- function(a, b, p) {
    prior_weight <- vapply(seq_along(target), function(i) {
      compensated_dot(c(target[i], -a[i], -b), c(1, 1, weights[i]))
    }, numeric(1))
    design_projection <- drop(local$design_factor %*% a)
    sd <- risk_sd(norm2(prior_factor %*% prior_weight), norm2(design_projection), abs(b * benchmark_se))
    list(a = a, b = b, p = p, sd = sd, prior_weight = prior_weight, design_projection = design_projection)
  }
  benchmark_weight <- fit$b / scale
  ideal_sd <- risk_sd(norm2(forwardsolve(t(prior_factor), fit$posterior_loading)),
                      norm2(local$design_factor %*% fit$a), abs(fit$b * s))
  selected <- if (is.finite(benchmark_weight)) actual_rule(fit$a, benchmark_weight, fit$p)
  x <- fit$x
  if (is.null(selected) || !is.finite(selected$sd) || !is.finite(ideal_sd) ||
      abs(selected$sd - ideal_sd) > sqrt(.Machine$double.eps) * selected$sd) {
    # The perspective solves the continuous problem. If rounding a benchmark
    # coefficient changes its effective loading, refit and compare nearby
    # representable rules, then evaluate the risk of the rule we return.
    pivot <- which.max(abs(weights))
    knot <- if (weights[pivot] == 0) 0 else target[pivot] / weights[pivot]
    approximate <- c(benchmark_weight, knot)
    nearby <- neighboring_coefficients(approximate[is.finite(approximate)])
    nearby <- unique(c(0, nearby[is.finite(nearby * benchmark_se)]))
    candidates <- lapply(nearby, function(b) {
      loading <- benchmark_residual(target, weights, b)
      if (any(!is.finite(loading))) return(NULL)
      refined <- affine_refit_areas(local, prior_factor, loading, abs(b * benchmark_se), radius)
      actual_rule(refined$a, b, refined$p)
    })
    candidates <- c(list(selected), candidates)
    risks <- vapply(candidates, function(rule) {
      if (!is.null(rule) && is.finite(rule$sd)) rule$sd else Inf
    }, numeric(1))
    best <- which.min(risks)
    if (!is.finite(risks[best])) stop("cannot represent a finite affine standard deviation", call. = FALSE)
    selected <- candidates[[best]]
    if (best != 1L) {
      design_sd <- norm2(selected$design_projection)
      x <- if (design_sd > 0) sign(selected$b) * radius * (selected$design_projection / design_sd) else
        numeric(length(target))
    }
  }
  a <- selected$a
  benchmark_weight <- selected$b
  center <- compensated_dot(c(selected$prior_weight, a, benchmark_weight), c(local$prior_mean, local$y, benchmark))
  sd <- selected$sd
  half_width <- central_normal_cutoff(level) * sd
  bounds <- interval_bounds(center, half_width)
  variance <- sd^2
  worst_cross_cov <- encode_cross_covariance(local, weights, benchmark_se, x)
  names(a) <- names(worst_cross_cov) <- area_names
  list(center = center, lower = bounds$lower, upper = bounds$upper,
       sd = sd, variance = variance, half_width = half_width, level = level,
       area_weights = a, benchmark_weight = benchmark_weight,
       worst_cross_cov = worst_cross_cov, perspective = selected$p)
}
