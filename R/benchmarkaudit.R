# A few small helpers keep linear algebra and input checks consistent.
inner <- function(x, y) sum(x * y)

norm2 <- function(x) {
  scale <- max(abs(x))
  if (!is.finite(scale) || scale == 0) {
    return(scale)
  }
  scale * sqrt(sum((x / scale)^2))
}

symmetrize <- function(matrix) (matrix + t(matrix)) / 2

finite_vector <- function(x, name, n = length(x)) {
  if (!is.numeric(x) || !is.null(dim(x)) || length(x) != n ||
      n == 0L || any(!is.finite(x))) {
    stop(name, " must be a finite numeric vector of length ", n, " (at least one)",
         call. = FALSE)
  }
}

covariance_factor <- function(x, name, n) {
  if (!is.matrix(x) || !is.numeric(x) || any(dim(x) != n) ||
      any(!is.finite(x)) || !isSymmetric(unname(x))) {
    stop(name, " must be a finite symmetric ", n, " by ", n, " matrix",
         call. = FALSE)
  }
  tryCatch(chol(symmetrize(x)), error = function(e) {
    stop(name, " must be positive definite", call. = FALSE)
  })
}

chol_solve <- function(factor, rhs) {
  backsolve(factor, forwardsolve(t(factor), rhs))
}

fit_local <- function(y, prior_mean, prior_cov, design_cov) {
  n <- length(y)
  finite_vector(y, "y")
  finite_vector(prior_mean, "prior_mean", n)
  covariance_factor(prior_cov, "prior_cov", n)
  design_factor <- covariance_factor(design_cov, "design_cov", n)
  prior_cov <- symmetrize(prior_cov)
  design_cov <- symmetrize(design_cov)
  sum_factor <- chol(prior_cov + design_cov)
  gain <- t(chol_solve(sum_factor, prior_cov))
  # This product avoids cancellation when either input covariance is small.
  cov <- symmetrize(gain %*% design_cov)
  mean <- drop(prior_mean + gain %*% (y - prior_mean))
  structure(
    list(y = y, prior_mean = prior_mean, prior_cov = prior_cov,
         design_cov = design_cov, mean = mean, cov = cov, gain = gain,
         design_factor = design_factor, sum_factor = sum_factor),
    class = "benchmarkaudit_local"
  )
}

benchmark_inputs <- function(local, weights, benchmark_se) {
  if (!inherits(local, "benchmarkaudit_local")) {
    stop("local must be the result of fit_local()", call. = FALSE)
  }
  finite_vector(weights, "weights", length(local$mean))
  finite_vector(benchmark_se, "benchmark_se", 1L)
  if (benchmark_se <= 0 || !is.finite(benchmark_se^2) || benchmark_se^2 == 0) {
    stop("benchmark_se must be positive with a representable variance", call. = FALSE)
  }
}

audit_inputs <- function(local, weights, benchmark_se, target, radius) {
  benchmark_inputs(local, weights, benchmark_se)
  finite_vector(target, "target", length(local$mean))
  finite_vector(radius, "radius", 1L)
  if (!any(target != 0)) {
    stop("target must be nonzero", call. = FALSE)
  }
  if (radius < 0 || radius > 1) {
    stop("radius must be between zero and one", call. = FALSE)
  }
}

benchmark_se_matches_sum <- function(local, weights, benchmark_se) {
  sum_se <- norm2(local$design_factor %*% weights)
  abs(benchmark_se - sum_se) <= 8 * .Machine$double.eps * benchmark_se
}

update_benchmark <- function(local, benchmark, weights, benchmark_se, cross_cov) {
  benchmark_inputs(local, weights, benchmark_se)
  n <- length(local$mean)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(cross_cov, "cross_cov", n)

  design_factor <- local$design_factor
  whitened <- forwardsolve(t(design_factor), cross_cov / benchmark_se)
  overlap <- norm2(whitened)
  tolerance <- 64 * .Machine$double.eps
  if (!is.finite(overlap) || overlap > 1 + tolerance) {
    # Near the PSD boundary, Cholesky whitening can amplify representational
    # roundoff by the condition number of its triangular factor.
    whitening_tolerance <- min(sqrt(.Machine$double.eps),
                               8 * .Machine$double.eps / rcond(design_factor))
    if (!is.finite(overlap) || overlap > 1 + whitening_tolerance) {
      stop("cross_cov makes the joint sampling covariance non-positive-semidefinite",
           call. = FALSE)
    }
  }
  adjustment <- drop(chol_solve(design_factor, cross_cov))
  loading <- weights - adjustment
  noise <- benchmark_se^2 * max(0, 1 - overlap) * (1 + overlap)
  duplicate_cov <- drop(local$design_cov %*% weights)
  duplicate <- benchmark_se_matches_sum(local, weights, benchmark_se) &&
    norm2(cross_cov - duplicate_cov) <= 8 * .Machine$double.eps * norm2(duplicate_cov)
  if (duplicate) {
    expected <- inner(weights, local$y)
    if (abs(benchmark - expected) >
        tolerance * max(abs(benchmark), sum(abs(weights * local$y)))) {
      stop("benchmark is inconsistent with a deterministic duplicate of the local estimates",
           call. = FALSE)
    }
    return(list(mean = local$mean, cov = local$cov, innovation = 0,
                innovation_variance = 0, overlap = 1, duplicate = TRUE))
  }

  projection <- drop(local$cov %*% loading)
  variance <- noise + inner(loading, projection)
  if (!is.finite(variance) || variance <= 0) {
    stop("the benchmark innovation variance is not numerically positive", call. = FALSE)
  }
  residual <- benchmark - inner(adjustment, local$y) - inner(loading, local$mean)
  gain <- projection / variance
  # This form preserves non-negative covariance on the noiseless boundary.
  remainder <- diag(n) - tcrossprod(gain, loading)
  cov <- remainder %*% local$cov %*% t(remainder) + noise * tcrossprod(gain)
  list(mean = local$mean + gain * residual, cov = symmetrize(cov),
       innovation = residual, innovation_variance = variance,
       overlap = min(overlap, 1), duplicate = FALSE)
}

target_geometry <- function(local, weights, benchmark_se, target) {
  Vt <- drop(local$cov %*% target)
  variance <- inner(target, Vt)
  if (!is.finite(variance) || variance <= 0) {
    stop("target has a non-positive or unrepresentable posterior variance", call. = FALSE)
  }
  alpha <- inner(weights, Vt)
  whitener <- t(local$design_factor)
  direction <- forwardsolve(whitener, Vt)
  scaled_norm <- norm2(direction)
  zero_gain_radius <- abs(alpha) / benchmark_se / scaled_norm
  # A matching sum SE implies that the duplicate is feasible. Cauchy-Schwarz
  # then rules out a cancellation radius above one, including after rounding.
  if (zero_gain_radius > 1 && benchmark_se_matches_sum(local, weights, benchmark_se)) {
    zero_gain_radius <- 1
  }
  list(variance = variance, alpha = alpha, direction = direction,
       scaled_norm = scaled_norm, zero_gain_radius = zero_gain_radius)
}

trust_region_minimum <- function(M, d, radius) {
  # Work on the unit ball to keep the multiplier well scaled at small radii.
  scale <- max(abs(radius * M), abs(d))
  spectrum <- eigen((radius / scale) * M, symmetric = TRUE)
  eigenvalues <- pmax(spectrum$values, 0)
  rhs <- drop(crossprod(spectrum$vectors, d / scale))
  coefficients <- function(penalty) rhs / (eigenvalues + penalty)
  if (all(eigenvalues > 0)) {
    candidate <- coefficients(0)
    if (norm2(candidate) <= 1) {
      return(radius * drop(spectrum$vectors %*% candidate))
    }
  }

  # The positive multiplier decreases the norm monotonically to one.
  upper <- norm2(rhs)
  norm_gap <- function(penalty) {
    if (penalty == 0 && any(eigenvalues == 0)) {
      return(.Machine$double.xmax)
    }
    norm2(coefficients(penalty)) - 1
  }
  penalty <- stats::uniroot(norm_gap, c(0, upper), f.upper = min(norm_gap(upper), 0),
                           tol = 1e-14)$root
  direction <- drop(spectrum$vectors %*% coefficients(penalty))
  radius * direction / norm2(direction)
}

benchmark_audit <- function(local, weights, benchmark_se, target, radius) {
  audit_inputs(local, weights, benchmark_se, target, radius)
  geometry <- target_geometry(local, weights, benchmark_se, target)
  variance <- geometry$variance
  s <- benchmark_se
  V <- local$cov
  L <- t(local$design_factor)
  scaled_weights <- weights / s
  Vw <- drop(V %*% scaled_weights)
  alpha <- (geometry$alpha / s) / sqrt(variance)
  b <- geometry$direction / sqrt(variance)
  Q0 <- 1 + inner(scaled_weights, Vw)
  independent_gain <- alpha^2 / Q0
  zero_gain_radius <- geometry$zero_gain_radius
  zero_gain_feasible <- zero_gain_radius <= 1
  witness <- sign(alpha) * zero_gain_radius * geometry$direction / geometry$scaled_norm

  x <- rep(0, length(target))
  gain <- independent_gain
  residual <- 0
  if (zero_gain_radius <= radius) {
    x <- witness
    gain <- 0
  } else if (radius > 0 && independent_gain > 0) {
    q <- forwardsolve(L, Vw)
    # P = L' (T + D)^(-1) L equals I - L^(-1) V L^(-T).
    P <- crossprod(forwardsolve(t(local$sum_factor), L))
    denominator <- function(x) {
      h <- scaled_weights - backsolve(local$design_factor, x)
      x_norm <- norm2(x)
      max(0, 1 - x_norm) * (1 + x_norm) + inner(h, V %*% h)
    }
    minimize_at <- function(g) {
      M <- tcrossprod(b) + g * P
      d <- alpha * b - g * q
      argmin <- trust_region_minimum(M, d, radius)
      numerator <- (alpha - inner(b, argmin))^2
      list(point = argmin, value = numerator - g * denominator(argmin))
    }
    loss <- function(fraction) {
      if (fraction == 0) {
        return((abs(alpha) - radius * norm2(b))^2)
      }
      minimize_at(fraction * independent_gain)$value
    }
    fraction <- stats::uniroot(loss, c(0, 1), f.upper = min(loss(1), 0),
                              tol = 1e-12)$root
    optimum <- minimize_at(fraction * independent_gain)
    x <- optimum$point
    gain <- (alpha - inner(b, x))^2 / denominator(x)
    residual <- optimum$value
  }

  list(local_variance = variance, independent_gain = independent_gain,
       guaranteed_gain = gain, zero_gain_radius = zero_gain_radius,
       zero_gain_witness = drop(s * (L %*% witness)),
       zero_gain_feasible = zero_gain_feasible,
       worst_cross_cov = drop(s * (L %*% x)),
       worst_overlap = norm2(x), solver_residual = residual)
}

robust_interval <- function(local, benchmark, weights, benchmark_se, target,
                            radius, level = 0.95) {
  audit_inputs(local, weights, benchmark_se, target, radius)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(level, "level", 1L)
  if (level <= 0 || level >= 1) {
    stop("level must be strictly between zero and one", call. = FALSE)
  }

  V <- local$cov
  s <- benchmark_se
  L <- t(local$design_factor)
  geometry <- target_geometry(local, weights, s, target)
  variance <- geometry$variance
  alpha <- geometry$alpha
  gamma <- s^2 + inner(weights, V %*% weights)
  independent_weight <- alpha / gamma
  design_loading <- function(lambda) {
    # L' A' (t - lambda * w) = L^(-1) V (t - lambda * w).
    forwardsolve(L, V %*% (target - lambda * weights))
  }
  weight <- 0
  if (alpha != 0 && radius < geometry$zero_gain_radius) {
    weight <- independent_weight
    if (radius > 0) {
      objective <- function(fraction) {
        lambda <- fraction * independent_weight
        lambda * (lambda * gamma - 2 * alpha) +
          2 * abs(lambda) * s * radius * norm2(design_loading(lambda))
      }
      optimum <- stats::optimize(objective, c(0, 2), tol = 1e-12)
      candidates <- c(0, optimum$minimum, 2)
      best <- which.min(c(0, optimum$objective, objective(2)))
      weight <- independent_weight * candidates[best]
    }
  }

  local_target <- target - weight * weights
  a <- design_loading(weight)
  a_norm <- norm2(a)
  worst_var <- inner(local_target, V %*% local_target) + weight^2 * s^2 +
    2 * abs(weight) * s * radius * a_norm
  worst_cross_cov <- rep(0, length(target))
  if (weight != 0 && a_norm > 0) {
    worst_cross_cov <- drop(sign(weight) * s * radius * (L %*% (a / a_norm)))
  }
  center <- inner(target, local$mean) + weight * (benchmark - inner(weights, local$mean))
  sd <- sqrt(worst_var)
  half_width <- -stats::qnorm((1 - level) / 2) * sd
  list(center = center, lower = center - half_width, upper = center + half_width,
       sd = sd, benchmark_weight = weight, worst_cross_cov = worst_cross_cov,
       local_variance = variance, level = level, half_width = half_width)
}
