# A few small helpers keep linear algebra and input checks consistent.
inner <- function(x, y) sum(x * y)

norm2 <- function(x) {
  scale <- max(abs(x))
  if (!is.finite(scale) || scale == 0) {
    return(scale)
  }
  scale * sqrt(sum((x / scale)^2))
}

symmetrize <- function(matrix) {
  transposed <- t(matrix)
  average <- matrix / 2 + transposed / 2
  identical_entries <- matrix == transposed
  average[identical_entries] <- matrix[identical_entries]
  average
}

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

area_order <- function(...) {
  orders <- list(...)
  area_names <- NULL
  for (argument in names(orders)) {
    labels <- orders[[argument]]
    if (is.null(labels)) {
      next
    }
    if (anyNA(labels) || any(!nzchar(labels)) || anyDuplicated(labels)) {
      stop(argument, " area names must be nonempty and unique", call. = FALSE)
    }
    if (is.null(area_names)) {
      area_names <- labels
    } else if (!identical(labels, area_names)) {
      stop(argument, " area names must match the fitted area order", call. = FALSE)
    }
  }
  area_names
}

fit_local <- function(y, prior_mean, prior_cov, design_cov) {
  n <- length(y)
  finite_vector(y, "y")
  finite_vector(prior_mean, "prior_mean", n)
  area_names <- area_order(y = names(y), prior_mean = names(prior_mean),
                           prior_cov_rows = rownames(prior_cov),
                           prior_cov_columns = colnames(prior_cov),
                           design_cov_rows = rownames(design_cov),
                           design_cov_columns = colnames(design_cov))
  prior_factor <- covariance_factor(prior_cov, "prior_cov", n)
  design_factor <- covariance_factor(design_cov, "design_cov", n)
  prior_cov <- symmetrize(prior_cov)
  design_cov <- symmetrize(design_cov)

  # A QR of stacked precision roots yields the posterior as a Gram product.
  # This keeps tiny contrast variances out of matrix differences.
  identity <- diag(n)
  prior_precision <- forwardsolve(t(prior_factor), identity)
  design_precision <- forwardsolve(t(design_factor), identity)
  precision <- qr(rbind(prior_precision, design_precision), LAPACK = TRUE)
  posterior_factor <- backsolve(qr.R(precision), identity)[order(precision$pivot), , drop = FALSE]
  orthogonal <- qr.Q(precision, complete = TRUE)
  design_rows <- n + seq_len(n)
  design_projection <- orthogonal[design_rows, seq_len(n), drop = FALSE]
  design_complement <- orthogonal[design_rows, design_rows, drop = FALSE]
  cov <- tcrossprod(posterior_factor)
  gain <- posterior_factor %*% crossprod(design_projection, design_precision)
  mean <- drop(prior_mean + gain %*% (y - prior_mean))
  names(y) <- names(prior_mean) <- names(mean) <- area_names
  if (!is.null(area_names)) {
    dimnames(prior_cov) <- dimnames(design_cov) <-
      dimnames(cov) <- dimnames(gain) <- list(area_names, area_names)
  }
  structure(
    list(y = y, prior_mean = prior_mean, prior_cov = prior_cov,
         design_cov = design_cov, mean = mean, cov = cov, gain = gain,
         area_names = area_names, design_factor = design_factor,
         posterior_factor = posterior_factor, design_projection = design_projection,
         design_complement = design_complement),
    class = "benchmarkaudit_local"
  )
}

posterior_coordinates <- function(local, vector) {
  drop(crossprod(local$posterior_factor, vector))
}

current_local_fit <- function(local) {
  if (!inherits(local, "benchmarkaudit_local")) {
    stop("local must be the result of fit_local()", call. = FALSE)
  }
  # Older fits stored the model inputs but did not cache the precision roots.
  if (is.null(local$posterior_factor)) {
    return(fit_local(local$y, local$prior_mean, local$prior_cov, local$design_cov))
  }
  local
}

benchmark_inputs <- function(local, weights, benchmark_se) {
  finite_vector(weights, "weights", length(local$mean))
  finite_vector(benchmark_se, "benchmark_se", 1L)
  if (benchmark_se <= 0 || !is.finite(benchmark_se^2) || benchmark_se^2 == 0) {
    stop("benchmark_se must be positive with a representable variance", call. = FALSE)
  }
  area_order(local = local$area_names, weights = names(weights))
}

audit_inputs <- function(local, weights, benchmark_se, target, radius) {
  area_names <- benchmark_inputs(local, weights, benchmark_se)
  finite_vector(target, "target", length(local$mean))
  finite_vector(radius, "radius", 1L)
  if (!any(target != 0)) {
    stop("target must be nonzero", call. = FALSE)
  }
  if (radius < 0 || radius > 1) {
    stop("radius must be between zero and one", call. = FALSE)
  }
  area_order(local = area_names, target = names(target))
}

sampling_schur <- function(design_cov, design_factor, cross_cov, benchmark_se) {
  L <- t(design_factor)
  whitened <- drop(forwardsolve(L, cross_cov))
  diagonal <- all(design_cov[row(design_cov) != col(design_cov)] == 0)
  projected_variance <- sum(whitened^2)
  if (diagonal) {
    diagonal_variance <- sum(cross_cov * (cross_cov / diag(design_cov)))
    if (is.finite(diagonal_variance)) {
      projected_variance <- diagonal_variance
    }
  }
  noise <- benchmark_se^2 - projected_variance
  if (noise < 0 && !diagonal && is.finite(projected_variance)) {
    # A componentwise bound allows the rounding seen in a correlated
    # triangular transformation, without granting slack merely because the
    # marginal scales differ.
    inverse <- abs(forwardsolve(L, diag(length(cross_cov))))
    local_scale <- abs(cross_cov) + drop(abs(L) %*% abs(whitened))
    bound <- 8 * .Machine$double.eps * norm2(inverse %*% local_scale)
    bound <- min(bound, sqrt(.Machine$double.eps) * benchmark_se)
    if (-noise <= bound * (sqrt(projected_variance) + benchmark_se)) {
      noise <- 0
    }
  }
  list(noise = noise, projected_variance = projected_variance)
}

update_benchmark <- function(local, benchmark, weights, benchmark_se, cross_cov) {
  local <- current_local_fit(local)
  area_names <- benchmark_inputs(local, weights, benchmark_se)
  n <- length(local$mean)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(cross_cov, "cross_cov", n)
  area_names <- area_order(local = area_names, cross_cov = names(cross_cov))

  D <- local$design_cov
  difference <- sampling_schur(D, local$design_factor, cross_cov, benchmark_se)
  noise <- difference$noise
  sum_cov <- drop(D %*% weights)
  sum_se <- sqrt(inner(weights, sum_cov))
  exact_sum <- all(cross_cov == sum_cov) && benchmark_se == sum_se
  epsilon <- .Machine$double.eps
  close_cov <- all(abs(cross_cov - sum_cov) <=
                     8 * epsilon * drop(abs(D) %*% abs(weights)))
  close_se <- abs(benchmark_se - sum_se) <= 8 * epsilon * benchmark_se
  duplicate <- exact_sum || (noise == 0 && close_cov && close_se)

  if (!is.finite(noise) || (noise < 0 && !exact_sum)) {
    stop("cross_cov makes the joint sampling covariance non-positive-semidefinite",
         call. = FALSE)
  }
  if (duplicate) {
    expected <- inner(weights, local$y)
    if (abs(benchmark - expected) >
        64 * epsilon * max(abs(benchmark), sum(abs(weights * local$y)))) {
      stop("benchmark is inconsistent with a deterministic duplicate of the local estimates",
           call. = FALSE)
    }
    posterior_mean <- local$mean
    posterior_cov <- local$cov
    names(posterior_mean) <- area_names
    if (!is.null(area_names)) {
      dimnames(posterior_cov) <- list(area_names, area_names)
    }
    return(list(mean = posterior_mean, cov = posterior_cov, innovation = 0,
                innovation_variance = 0, overlap = 1, duplicate = TRUE))
  }

  adjustment <- drop(chol_solve(local$design_factor, cross_cov))
  loading <- if (all(cross_cov == sum_cov)) rep(0, n) else weights - adjustment
  if (all(loading == 0)) {
    adjustment <- weights
  }
  coordinates <- posterior_coordinates(local, loading)
  projection <- drop(local$posterior_factor %*% coordinates)
  variance <- noise + sum(coordinates^2)
  if (!is.finite(variance) || variance <= 0) {
    stop("the benchmark innovation variance is not numerically positive", call. = FALSE)
  }
  residual <- benchmark - inner(adjustment, local$y) - inner(loading, local$mean)
  gain <- projection / variance
  factor <- local$posterior_factor - tcrossprod(gain, coordinates)
  cov <- tcrossprod(factor) + tcrossprod(sqrt(noise) * gain)
  mean <- local$mean + gain * residual
  names(mean) <- area_names
  if (!is.null(area_names)) {
    dimnames(cov) <- list(area_names, area_names)
  }
  list(mean = mean, cov = cov, innovation = residual, innovation_variance = variance,
       overlap = if (noise == 0) 1 else sqrt(difference$projected_variance) / benchmark_se,
       duplicate = FALSE)
}

target_geometry <- function(local, weights, benchmark_se, target) {
  target_coordinates <- posterior_coordinates(local, target)
  benchmark_coordinates <- posterior_coordinates(local, weights)
  variance <- sum(target_coordinates^2)
  if (!is.finite(variance) || variance <= 0) {
    stop("target has a non-positive or unrepresentable posterior variance", call. = FALSE)
  }
  alpha <- inner(benchmark_coordinates, target_coordinates)
  direction <- drop(local$design_projection %*% target_coordinates)
  scaled_norm <- norm2(direction)
  zero_gain_radius <- abs(alpha) / benchmark_se / scaled_norm
  if (length(target) == 1L) {
    zero_gain_radius <- abs(weights) * sqrt(local$design_cov[1, 1]) / benchmark_se
  }
  list(variance = variance, alpha = alpha, direction = direction,
       target_coordinates = target_coordinates, benchmark_coordinates = benchmark_coordinates,
       scaled_norm = scaled_norm, zero_gain_radius = zero_gain_radius)
}

trust_region_minimum <- function(M, d, radius) {
  # Work on the unit ball to keep the multiplier well scaled at small radii.
  scale <- max(abs(radius * M), abs(d))
  if (!any(d != 0) || scale == 0) {
    return(rep(0, length(d)))
  }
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

  # Bracket the multiplier at its own scale. A fixed absolute root tolerance
  # can otherwise replace a small positive multiplier by the endpoint zero.
  upper <- norm2(rhs)
  norm_gap <- function(penalty) norm2(coefficients(penalty)) - 1
  lower <- upper / 2
  while (lower > .Machine$double.xmin && norm_gap(lower) < 0) {
    upper <- lower
    lower <- upper / 2
  }
  penalty <- lower * stats::uniroot(function(fraction) norm_gap(lower * fraction),
                                    c(1, 2), tol = 4 * .Machine$double.eps,
                                    f.lower = max(norm_gap(lower), 0),
                                    f.upper = min(norm_gap(upper), 0))$root
  direction <- drop(spectrum$vectors %*% coefficients(penalty))
  radius * direction / norm2(direction)
}

scalar_minimum <- function(design_var, local_var, weights, benchmark_se, radius) {
  # After rescaling, minimize (k - |x|)^2 / (1 - x^2), with
  # k = |w| sqrt(D) / s. The feasible interior stationary point is 1/k.
  signal <- abs(weights) * sqrt(design_var)
  stationary <- benchmark_se / signal
  if (stationary <= radius) {
    # Evaluate k^2 - 1 as a product so nearly equal scales stay distinct.
    ratio <- (local_var / design_var) * ((signal - benchmark_se) / benchmark_se) *
      ((signal + benchmark_se) / benchmark_se)
    gain <- if (ratio <= 1) ratio / (1 + ratio) else 1 / (1 + 1 / ratio)
    return(list(x = sign(weights) * stationary, gain = gain))
  }
  gap <- if (radius > 0.5) {
    (signal - benchmark_se) + benchmark_se * (1 - radius)
  } else {
    signal - benchmark_se * radius
  }
  load <- sqrt(local_var / design_var) * (gap / benchmark_se)
  sigma <- sqrt((1 - radius) * (1 + radius))
  gain <- (load / norm2(c(load, sigma)))^2
  list(x = sign(weights) * radius, gain = gain)
}

multivariate_minimum <- function(local, weights, benchmark_se, geometry,
                                 radius, independent_gain) {
  s <- benchmark_se
  target_unit <- geometry$target_coordinates / sqrt(geometry$variance)
  benchmark_coord <- geometry$benchmark_coordinates / s
  alpha <- inner(target_unit, benchmark_coord)
  b <- drop(local$design_projection %*% target_unit)
  q <- drop(local$design_projection %*% benchmark_coord)
  P <- tcrossprod(local$design_complement)
  Q0 <- 1 + sum(benchmark_coord^2)
  zero <- rep(0, length(weights))
  scaled_sum <- drop(local$design_factor %*% weights) / s
  scaled_sum_norm <- norm2(scaled_sum)
  radial <- (scaled_sum / scaled_sum_norm) * min(radius, scaled_sum_norm, 1 / scaled_sum_norm)
  # Keep the numerator as a projection of the residual loading. Evaluate the
  # denominator in factored form so it stays nonnegative near the unit sphere.
  evaluate <- function(x, gain) {
    x_norm <- norm2(x)
    if (x_norm > radius) {
      x <- x * (radius / x_norm)
      x_norm <- norm2(x)
    }
    loading <- benchmark_coord - drop(crossprod(local$design_projection, x))
    denominator <- max(0, 1 - x_norm) * (1 + x_norm) + sum(loading^2)
    numerator <- inner(target_unit, loading)^2
    if (denominator <= 0) {
      return(list(point = x, gain = Inf, value = Inf))
    }
    list(point = x, gain = numerator / denominator, value = numerator - gain * denominator)
  }

  minimize_at <- function(gain) {
    M <- tcrossprod(b) + gain * P
    d <- alpha * b - gain * q
    estimate <- trust_region_minimum(M, d, radius)
    candidates <- lapply(list(estimate, radial, zero), evaluate, gain = gain)
    candidates[[which.min(vapply(candidates, function(candidate) candidate$value, 0.0))]]
  }
  endpoint <- minimize_at(independent_gain)
  if (endpoint$value >= 0) {
    return(list(point = zero, gain = independent_gain, value = 0))
  }
  numerator_lower <- max(0, abs(alpha) - radius * norm2(b))^2
  denominator_upper <- Q0 + 2 * radius * norm2(q)
  lower_fraction <- max(.Machine$double.xmin,
                        (numerator_lower / denominator_upper) / independent_gain / 2)
  log_lower <- log(lower_fraction)
  loss <- function(log_fraction) minimize_at(independent_gain * exp(log_fraction))$value
  lower_value <- loss(log_lower)
  if (lower_value <= 0) {
    log_lower <- log(.Machine$double.xmin)
    lower_value <- loss(log_lower)
  }
  optimum <- if (lower_value > 0) {
    root <- stats::uniroot(loss, c(log_lower, 0), f.lower = lower_value,
                           f.upper = endpoint$value, tol = 8 * .Machine$double.eps)$root
    minimize_at(independent_gain * exp(root))
  } else {
    minimize_at(0)
  }
  # Independence is feasible for every budget. Keep the best attainable
  # candidate if computation near a degeneracy cannot improve on it.
  if (optimum$gain > independent_gain) {
    return(list(point = zero, gain = independent_gain, value = 0))
  }
  optimum
}

encode_cross_covariance <- function(local, weights, benchmark_se, x) {
  cross <- drop(benchmark_se * (t(local$design_factor) %*% x))
  if (norm2(x) < 1 - 16 * .Machine$double.eps) {
    return(cross)
  }
  sum_cov <- drop(local$design_cov %*% weights)
  sum_se <- sqrt(inner(weights, sum_cov))
  if (benchmark_se == sum_se &&
      norm2(cross - sum_cov) <= 8 * .Machine$double.eps * norm2(sum_cov)) {
    return(sum_cov)
  }
  # A computed unit vector can encode infinitesimally outside the PSD ball.
  # Return an inward-rounded covariance whenever this encoding is infeasible.
  result <- sampling_schur(local$design_cov, local$design_factor, cross, benchmark_se)
  if (result$noise < 0) {
    cross <- cross * (benchmark_se / sqrt(result$projected_variance)) *
      (1 - 4 * .Machine$double.eps)
  }
  cross
}

benchmark_audit <- function(local, weights, benchmark_se, target, radius) {
  local <- current_local_fit(local)
  area_names <- audit_inputs(local, weights, benchmark_se, target, radius)
  geometry <- target_geometry(local, weights, benchmark_se, target)
  variance <- geometry$variance
  s <- benchmark_se
  L <- t(local$design_factor)
  scaled_benchmark <- geometry$benchmark_coordinates / s
  alpha <- geometry$alpha / s / sqrt(variance)
  independent_gain <- alpha^2 / (1 + sum(scaled_benchmark^2))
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
    if (length(target) == 1L) {
      solution <- scalar_minimum(local$design_cov[1, 1], local$cov[1, 1], weights, s, radius)
      x <- solution$x
      gain <- solution$gain
    } else {
      solution <- multivariate_minimum(local, weights, s, geometry, radius, independent_gain)
      x <- solution$point
      gain <- solution$gain
      residual <- solution$value
    }
  }

  zero_gain_witness <- if (zero_gain_feasible) {
    encode_cross_covariance(local, weights, s, witness)
  } else {
    drop(s * (L %*% witness))
  }
  worst_cross_cov <- encode_cross_covariance(local, weights, s, x)
  names(zero_gain_witness) <- names(worst_cross_cov) <- area_names
  list(local_variance = variance, independent_gain = independent_gain,
       guaranteed_gain = gain, zero_gain_radius = zero_gain_radius,
       zero_gain_witness = zero_gain_witness, zero_gain_feasible = zero_gain_feasible,
       worst_cross_cov = worst_cross_cov, worst_overlap = norm2(x),
       solver_residual = residual)
}

robust_interval <- function(local, benchmark, weights, benchmark_se, target,
                            radius, level = 0.95) {
  local <- current_local_fit(local)
  area_names <- audit_inputs(local, weights, benchmark_se, target, radius)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(level, "level", 1L)
  if (level <= 0 || level >= 1) {
    stop("level must be strictly between zero and one", call. = FALSE)
  }

  s <- benchmark_se
  geometry <- target_geometry(local, weights, s, target)
  variance <- geometry$variance
  alpha <- geometry$alpha
  gamma <- s^2 + sum(geometry$benchmark_coordinates^2)
  independent_weight <- alpha / gamma
  posterior_loading <- function(lambda) {
    geometry$target_coordinates - lambda * geometry$benchmark_coordinates
  }
  design_loading <- function(lambda) {
    # L' A' (t - lambda * w) = L^(-1) V (t - lambda * w).
    drop(local$design_projection %*% posterior_loading(lambda))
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

  a <- design_loading(weight)
  a_norm <- norm2(a)
  worst_var <- sum(posterior_loading(weight)^2) + weight^2 * s^2 +
    2 * abs(weight) * s * radius * a_norm
  worst_cross_cov <- rep(0, length(target))
  if (weight != 0 && a_norm > 0) {
    x <- sign(weight) * radius * (a / a_norm)
    worst_cross_cov <- encode_cross_covariance(local, weights, s, x)
  }
  names(worst_cross_cov) <- area_names
  center <- inner(target, local$mean) + weight * (benchmark - inner(weights, local$mean))
  sd <- sqrt(worst_var)
  half_width <- -stats::qnorm((1 - level) / 2) * sd
  list(center = center, lower = center - half_width, upper = center + half_width,
       sd = sd, benchmark_weight = weight, worst_cross_cov = worst_cross_cov,
       local_variance = variance, level = level, half_width = half_width)
}
