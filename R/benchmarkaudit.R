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
  # Apply the two information weights to their own means. Subtracting the
  # prior mean from the observations can erase the data before the update.
  prior_gain <- posterior_factor %*% crossprod(prior_precision %*% posterior_factor, prior_precision)
  mean <- drop(prior_gain %*% prior_mean + gain %*% y)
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
  if (benchmark_se <= 0) {
    stop("benchmark_se must be positive", call. = FALSE)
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

binary_unit <- function(x) 2^min(1023, floor(log2(x)))

# Evaluate a product over two scales when an intermediate quotient overflows.
product_ratio <- function(a, b, c, d = 1) {
  if (a == 0 || b == 0) return(0)
  if (!is.finite(b)) return(a * b)
  values <- c(a, b, c, d)
  scales <- vapply(abs(values), binary_unit, numeric(1))
  fraction <- values / scales
  factor <- (fraction[1] * fraction[2]) / (fraction[3] * fraction[4])
  adjustment <- binary_unit(abs(factor))
  power <- sum(log2(scales) * c(1, 1, -1, -1)) + log2(adjustment)
  if (power > 1023) return(sign(factor) * Inf)
  if (power < -1075) return(0)
  mantissa <- factor / adjustment
  if (power == -1075) mantissa <- mantissa / 2
  mantissa * 2^max(-1074, power)
}

central_normal_cutoff <- function(level) {
  if (level < sqrt(.Machine$double.eps)) {
    # The inverse central normal probability is linear to relative double
    # precision here; subtracting the level from one can erase it entirely.
    return(sqrt(pi / 2) * level)
  }
  stats::qnorm((1 - level) / 2, lower.tail = FALSE)
}

product_remainder <- function(left, right, products) {
  high <- function(x) {
    step <- 2^pmax(-1074, floor(log2(abs(x))) - 25)
    trunc(x / step) * step
  }
  left_high <- high(left)
  right_high <- high(right)
  left_low <- left - left_high
  right_low <- right - right_high
  left_low * right_low -
    (((products - left_high * right_high) - left_low * right_high) - left_high * right_low)
}

sum_product_terms <- function(left, right, products) {
  total <- 0
  correction <- 0
  for (term in c(products, product_remainder(left, right, products))) {
    next_total <- total + term
    offset <- next_total - total
    correction <- correction + ((total - (next_total - offset)) + (term - offset))
    total <- next_total
  }
  total + correction
}

compensated_dot <- function(left, right) {
  products <- left * right
  if (all(is.finite(products)) &&
      max(abs(products), 0) <= .Machine$double.xmax / (2 * length(products))) {
    return(sum_product_terms(left, right, products))
  }
  if (!all(is.finite(c(left, right)))) return(sum(products))

  # Admit signed cancellation even when a product or partial sum would
  # overflow. Combine nearby binary exponents before restoring their scale.
  nonzero <- left != 0 & right != 0
  left <- left[nonzero]
  right <- right[nonzero]
  left_power <- pmin(1023, floor(log2(abs(left))))
  right_power <- pmin(1023, floor(log2(abs(right))))
  left <- left / 2^left_power
  right <- right / 2^right_power
  powers <- left_power + right_power
  while (length(powers) > 1L) {
    top <- max(powers)
    group <- powers >= top - 500
    # A lone leading product this far above the rest fixes the rounded sum.
    if (sum(group) == 1L) {
      left <- left[group]
      right <- right[group]
      powers <- powers[group]
      break
    }
    scaled <- left[group] * 2^(powers[group] - top)
    total <- sum_product_terms(scaled, right[group], scaled * right[group])
    left <- left[!group]
    right <- right[!group]
    powers <- powers[!group]
    if (total != 0) {
      power <- floor(log2(abs(total)))
      left <- c(left, total / 2^power)
      right <- c(right, 1)
      powers <- c(powers, top + power)
    }
  }
  if (!length(powers)) return(0)
  scale <- max(-1074, min(1023, powers))
  (left * right * 2^(powers - scale)) * 2^scale
}

sum_remainder <- function(left, right, rounded) {
  ifelse(abs(left) >= abs(right), (left - rounded) + right, (right - rounded) + left)
}

benchmark_residual <- function(target, weights, coefficient) {
  product <- coefficient * weights
  residual <- target - product
  finite <- is.finite(product) & is.finite(residual)
  product_part <- product[finite]
  rounded <- residual[finite]
  sum_error <- sum_remainder(target[finite], -product_part, rounded)
  product_error <- product_remainder(rep(coefficient, sum(finite)), weights[finite], product_part)
  residual[finite] <- rounded + (sum_error - product_error)
  for (i in which(!finite)) {
    residual[i] <- compensated_dot(c(target[i], -coefficient), c(1, weights[i]))
  }
  residual
}

adjacent_double <- function(value, direction) {
  magnitude <- abs(value)
  unit <- binary_unit(magnitude)
  if (unit > magnitude || (unit == magnitude && sign(value) != direction)) {
    unit <- unit / 2
  }
  value + direction * max(2^-1074, unit * .Machine$double.eps)
}

# Include the representable coefficients immediately beside an approximate optimum.
neighboring_coefficients <- function(coefficients) {
  unique(c(coefficients, vapply(coefficients, adjacent_double, numeric(1), direction = -1),
           vapply(coefficients, adjacent_double, numeric(1), direction = 1)))
}

interval_bounds <- function(center, half_width) {
  lower <- center - half_width
  upper <- center + half_width
  if (is.finite(center) && is.finite(half_width)) {
    # Move only inward-rounded bounds. This also protects intervals whose
    # half-width is smaller than the spacing of doubles near their center.
    if (is.finite(lower) && sum_remainder(center, -half_width, lower) < 0) {
      lower <- adjacent_double(lower, -1)
    }
    if (is.finite(upper) && sum_remainder(center, half_width, upper) > 0) {
      upper <- adjacent_double(upper, 1)
    }
  }
  list(lower = lower, upper = upper)
}

# Remove the component of a target in the loading direction without
# subtracting a rounded scalar multiple of the loading.
anchor_residual <- function(target, loading, pivot) {
  target_unit <- binary_unit(max(abs(target)))
  scaled_target <- target / target_unit
  scaled_loading <- loading / binary_unit(abs(loading[pivot]))
  anchor <- scaled_loading[pivot]
  vapply(seq_along(target), function(i) {
    cross <- compensated_dot(c(scaled_target[i], -scaled_target[pivot]),
                             c(anchor, scaled_loading[i]))
    (cross / anchor) * target_unit
  }, numeric(1))
}

conditional_target_variance <- function(local, target, loading, coordinates, noise_share) {
  projected <- posterior_coordinates(local, target)
  coordinate_sd <- norm2(coordinates)
  if (coordinate_sd == 0 || !any(target != 0)) return(sum(projected^2))
  direction <- coordinates / coordinate_sd
  residual <- anchor_residual(target, loading, which.max(abs(loading)))
  orthogonal <- posterior_coordinates(local, residual)
  orthogonal <- orthogonal - inner(orthogonal, direction) * direction
  norm2(c(orthogonal, noise_share * inner(projected, direction)))^2
}

sampling_schur <- function(design_cov, design_factor, cross_cov, benchmark_se,
                           allow_roundoff = TRUE) {
  unit <- binary_unit(benchmark_se)
  s <- benchmark_se / unit
  cross <- cross_cov / unit
  L <- t(design_factor)
  if (any(!is.finite(cross))) {
    return(list(noise = -Inf, overlap = Inf, unit = unit))
  }
  whitened <- drop(forwardsolve(L, cross))
  projected <- norm2(whitened)
  noise <- s^2 - projected^2
  diagonal <- all(design_cov[row(design_cov) != col(design_cov)] == 0)
  adjustment <- if (diagonal) cross / diag(design_cov) else drop(backsolve(design_factor, whitened))
  epsilon <- .Machine$double.eps
  if (is.finite(noise) && abs(noise) <= sqrt(epsilon) * s^2) {
    residual_at <- function(coef) vapply(seq_along(cross), function(i) {
      compensated_dot(c(cross[i], -design_cov[i, ]), c(1, coef))
    }, numeric(1))
    residual <- residual_at(adjustment)
    solve_adjustment <- function(rhs) {
      if (diagonal) rhs / diag(design_cov) else drop(chol_solve(design_factor, rhs))
    }
    for (i in 1:2) {
      adjustment <- adjustment + solve_adjustment(residual)
      residual <- residual_at(adjustment)
    }
    # At an approximate solution a, c'D^-1c = c'a + a'r + r'D^-1r
    # for r = c - Da. The residual correction avoids losing the sign to
    # cancellation after the solve.
    projected_remainder <- compensated_dot(residual, solve_adjustment(residual))
    noise <- compensated_dot(c(s, -cross, -adjustment), c(s, adjustment, residual)) -
      projected_remainder
    if (any(residual != 0)) {
      accuracy <- 16 * epsilon^2 * (s^2 + sum(abs(cross * adjustment)))
      if (abs(noise) <= accuracy) noise <- 0
    }
    if (noise < 0 && !diagonal && allow_roundoff) {
      # The first-order effect of rounding c and s uses the coefficients
      # of the refined solve. Ill conditioning alone is not a license to
      # accept a substantially negative variance.
      bound <- 2 * epsilon * (s^2 + sum(abs(cross * adjustment)))
      if (-noise <= bound) noise <- 0
    }
  }
  list(noise = noise, overlap = projected / s, unit = unit, adjustment = adjustment)
}

update_benchmark <- function(local, benchmark, weights, benchmark_se, cross_cov, target = NULL) {
  local <- current_local_fit(local)
  area_names <- benchmark_inputs(local, weights, benchmark_se)
  n <- length(local$mean)
  finite_vector(benchmark, "benchmark", 1L)
  finite_vector(cross_cov, "cross_cov", n)
  area_names <- area_order(local = area_names, cross_cov = names(cross_cov))
  if (!is.null(target)) {
    finite_vector(target, "target", n)
    area_names <- area_order(local = area_names, target = names(target))
  }

  D <- local$design_cov
  difference <- sampling_schur(D, local$design_factor, cross_cov, benchmark_se)
  noise <- difference$noise
  unit <- binary_unit(max(abs(weights), benchmark_se))
  weights <- weights / unit
  observed <- benchmark / unit
  cross <- cross_cov / unit
  s <- benchmark_se / unit
  sum_cov <- drop(D %*% weights)
  sum_se <- sqrt(inner(weights, sum_cov))
  exact_sum <- all(cross == sum_cov) && s == sum_se
  if (!is.finite(noise) || (noise < 0 && !exact_sum)) {
    stop("cross_cov makes the joint sampling covariance non-positive-semidefinite",
         call. = FALSE)
  }
  covariance_unit_ratio <- difference$unit / unit
  adjustment <- difference$adjustment * covariance_unit_ratio
  loading <- weights - adjustment
  duplicate <- exact_sum || (noise == 0 && all(loading == 0))
  if (duplicate) {
    if (!is.finite(observed)) {
      weights <- weights * unit
      observed <- benchmark
    }
    discrepancy <- compensated_dot(c(observed, -weights), c(1, local$y))
    roundoff <- 64 * .Machine$double.eps
    allowance <- max(roundoff * abs(observed), sum(abs(weights) * (roundoff * abs(local$y))))
    if (!is.finite(discrepancy) || abs(discrepancy) > allowance) {
      stop("benchmark is inconsistent with a deterministic duplicate of the local estimates. Check benchmark against the weighted sum of y.",
           call. = FALSE)
    }
    posterior_mean <- local$mean
    posterior_cov <- local$cov
    names(posterior_mean) <- area_names
    if (!is.null(area_names)) {
      dimnames(posterior_cov) <- list(area_names, area_names)
    }
    result <- list(mean = posterior_mean, cov = posterior_cov, innovation = 0,
                   innovation_variance = 0, overlap = 1, duplicate = TRUE)
    if (!is.null(target)) result$target_variance <- sum(posterior_coordinates(local, target)^2)
    return(result)
  }

  noise_sd <- sqrt(noise) * covariance_unit_ratio
  coordinates <- posterior_coordinates(local, loading)
  innovation_sd <- norm2(c(noise_sd, coordinates))
  if (!is.finite(innovation_sd) || innovation_sd <= 0) {
    stop("the benchmark innovation variance is not numerically positive", call. = FALSE)
  }
  standardized <- coordinates / innovation_sd
  projection <- drop(local$posterior_factor %*% standardized)
  # A small innovation can be the rounding remainder of the individual
  # products. Accumulate the complete signed expression before rounding.
  residual <- if (is.finite(observed)) {
    compensated_dot(c(observed, -adjustment, -loading), c(1, local$y, local$mean))
  } else Inf
  if (is.finite(residual)) {
    innovation <- residual * unit
    residual_unit <- 1
  } else {
    innovation <- compensated_dot(c(benchmark, -unit * adjustment, -unit * loading),
                                  c(1, local$y, local$mean))
    residual <- innovation
    residual_unit <- unit
  }
  factor <- local$posterior_factor - tcrossprod(projection, standardized)
  noise_share <- noise_sd / innovation_sd
  cov <- tcrossprod(factor) + tcrossprod(noise_share * projection)
  residual_score <- (residual / innovation_sd) / residual_unit
  change <- if (is.finite(residual_score) &&
                (abs(residual_score) >= .Machine$double.xmin || residual == 0)) {
    projection * residual_score
  } else {
    vapply(projection, product_ratio, numeric(1), b = residual, c = innovation_sd, d = residual_unit)
  }
  mean <- local$mean + change
  anchored <- which(loading != 0)
  if (length(anchored) == 1L && noise_share <= .5) {
    # Form the precisely measured component around the benchmark itself:
    # adding the full innovation to the local mean can lose its center.
    observation <- if (is.finite(observed)) {
      compensated_dot(c(observed, -adjustment), c(1, local$y)) / loading[anchored]
    } else {
      adjusted <- compensated_dot(c(benchmark, -unit * adjustment), c(1, local$y))
      product_ratio(1, adjusted, loading[anchored], unit)
    }
    if (is.finite(observation)) {
      correction <- noise_share * (noise_share * local$mean[anchored])
      mean[anchored] <- compensated_dot(c(observation, -noise_share, correction),
                                       c(1, noise_share * observation, 1))
    }
  }
  names(mean) <- area_names
  if (!is.null(area_names)) {
    dimnames(cov) <- list(area_names, area_names)
  }
  result <- list(mean = mean, cov = cov, innovation = innovation,
                 innovation_variance = (innovation_sd * unit)^2,
                 overlap = if (noise == 0) 1 else min(1, difference$overlap), duplicate = FALSE)
  if (!is.null(target)) {
    result$target_variance <- conditional_target_variance(local, target, loading, coordinates, noise_share)
  }
  result
}

target_geometry <- function(local, weights, benchmark_se, target) {
  target_coordinates <- posterior_coordinates(local, target)
  benchmark_coordinates <- posterior_coordinates(local, weights)
  variance <- sum(target_coordinates^2)
  sd <- sqrt(variance)
  if (is.finite(variance) && variance < .Machine$double.xmin) {
    # Squaring first can round away precision that is still present in the SD.
    sd <- norm2(target_coordinates)
    variance <- sd^2
  }
  if (!is.finite(variance) || variance <= 0) {
    stop("target has a non-positive or unrepresentable posterior variance", call. = FALSE)
  }
  alpha <- inner(benchmark_coordinates, target_coordinates)
  direction <- drop(local$design_projection %*% target_coordinates)
  scaled_norm <- norm2(direction)
  zero_gain_radius <- if (alpha == 0) 0 else abs(alpha) / benchmark_se / scaled_norm
  if (length(target) == 1L) {
    zero_gain_radius <- abs(weights) * local$design_factor[1, 1] / benchmark_se
  }
  if (zero_gain_radius > 1) {
    aggregate_variance <- inner(weights, local$design_cov %*% weights)
    if (is.finite(aggregate_variance) && aggregate_variance >= 0 &&
        (length(target) != 1L || aggregate_variance >= .Machine$double.xmin) &&
        benchmark_se == sqrt(aggregate_variance)) zero_gain_radius <- 1
  }
  list(variance = variance, sd = sd, alpha = alpha, direction = direction,
       target_coordinates = target_coordinates, benchmark_coordinates = benchmark_coordinates,
       scaled_norm = scaled_norm, zero_gain_radius = zero_gain_radius)
}

trust_region_minimum <- function(M, d, radius) {
  # Work on the unit ball to keep the multiplier well scaled at small radii.
  scale <- max(abs(radius * M), abs(d))
  if (!any(d != 0) || scale == 0) {
    return(rep(0, length(d)))
  }
  spectrum <- eigen((radius * M) / scale, symmetric = TRUE)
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

scalar_minimum <- function(design_sd, local_sd, weights, benchmark_se, radius) {
  # After rescaling, minimize (k - |x|)^2 / (1 - x^2), with
  # k = |w| sqrt(D) / s. The feasible interior stationary point is 1/k.
  signal <- abs(weights) * design_sd
  local_share <- local_sd / design_sd
  relative_loading <- function(gap) {
    ratio <- gap / benchmark_se
    if (benchmark_se == 0 || (is.finite(ratio) && local_share >= .Machine$double.xmin)) {
      return(local_share * ratio)
    }
    product_ratio(local_sd, gap, benchmark_se, design_sd)
  }
  stationary <- benchmark_se / signal
  if (stationary <= radius) {
    # Evaluate k^2 - 1 as a product so nearly equal scales stay distinct.
    ratio <- relative_loading(signal - benchmark_se) * relative_loading(signal + benchmark_se)
    gain <- if (ratio <= 1) ratio / (1 + ratio) else 1 / (1 + 1 / ratio)
    return(list(x = sign(weights) * stationary, gain = gain))
  }
  gap <- if (radius > 0.5) {
    (signal - benchmark_se) + benchmark_se * (1 - radius)
  } else {
    signal - benchmark_se * radius
  }
  load <- relative_loading(gap)
  sigma <- sqrt((1 - radius) * (1 + radius))
  gain <- if (is.infinite(load)) 1 else (load / norm2(c(load, sigma)))^2
  list(x = sign(weights) * radius, gain = gain)
}

multivariate_minimum <- function(local, weights, benchmark_se, geometry,
                                 radius, independent_gain) {
  s <- benchmark_se
  target_unit <- geometry$target_coordinates / geometry$sd
  benchmark_sd <- norm2(c(s, geometry$benchmark_coordinates))
  benchmark_coord <- geometry$benchmark_coordinates / benchmark_sd
  noise_share <- s / benchmark_sd
  alpha <- inner(target_unit, benchmark_coord)
  b <- noise_share * drop(local$design_projection %*% target_unit)
  q <- noise_share * drop(local$design_projection %*% benchmark_coord)
  P <- tcrossprod(noise_share * local$design_complement)
  Q0 <- noise_share^2 + sum(benchmark_coord^2)
  zero <- rep(0, length(weights))
  sum_direction <- drop(local$design_factor %*% weights)
  sum_sd <- norm2(sum_direction)
  radial <- if (sum_sd > 0 && s > 0) {
    (sum_direction / sum_sd) * min(radius, sum_sd / s, s / sum_sd)
  } else zero
  # Keep the numerator as a projection of the residual loading. Evaluate the
  # denominator in factored form so it stays nonnegative near the unit sphere.
  evaluate <- function(x, gain) {
    x_norm <- norm2(x)
    if (x_norm > radius) {
      x <- x * (radius / x_norm)
      x_norm <- norm2(x)
    }
    loading <- benchmark_coord - noise_share * drop(crossprod(local$design_projection, x))
    denominator <- noise_share^2 * max(0, 1 - x_norm) * (1 + x_norm) + sum(loading^2)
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
  if (norm2(x) < 1 - sqrt(.Machine$double.eps) || any(!is.finite(cross))) {
    return(cross)
  }
  unit <- binary_unit(max(abs(weights), benchmark_se))
  working_weights <- weights / unit
  sum_cov <- drop(local$design_cov %*% working_weights)
  sum_se <- sqrt(inner(working_weights, sum_cov))
  if (benchmark_se / unit == sum_se &&
      norm2(cross / unit - sum_cov) <= 8 * .Machine$double.eps * norm2(sum_cov)) {
    return(unit * sum_cov)
  }
  # Whitened coordinates can underestimate the rounding error when encoding
  # a boundary point. Use the signed Schur complement and recheck the result.
  margin <- 4 * .Machine$double.eps
  repeat {
    result <- sampling_schur(local$design_cov, local$design_factor, cross, benchmark_se,
                             allow_roundoff = FALSE)
    if (result$noise >= 0) return(cross)
    scaled_se <- benchmark_se / result$unit
    overshoot <- sqrt(1 - result$noise / scaled_se^2)
    cross <- cross * ((1 - margin) / overshoot)
    margin <- min(1, 2 * margin)
  }
}

benchmark_audit <- function(local, weights, benchmark_se, target, radius) {
  local <- current_local_fit(local)
  area_names <- audit_inputs(local, weights, benchmark_se, target, radius)
  unit <- binary_unit(max(abs(weights), benchmark_se))
  working_weights <- weights / unit
  s <- benchmark_se / unit
  geometry <- target_geometry(local, working_weights, s, target)
  variance <- geometry$variance
  L <- t(local$design_factor)
  benchmark_sd <- norm2(c(s, geometry$benchmark_coordinates))
  target_unit <- geometry$target_coordinates / geometry$sd
  independent_gain <- min(1, inner(target_unit, geometry$benchmark_coordinates / benchmark_sd)^2)
  zero_gain_radius <- geometry$zero_gain_radius
  zero_gain_feasible <- zero_gain_radius <= 1
  direction <- if (zero_gain_radius == 0) numeric(length(target)) else
    geometry$direction / geometry$scaled_norm

  x <- rep(0, length(target))
  gain <- independent_gain
  residual <- 0
  if (zero_gain_radius <= radius) {
    x <- sign(geometry$alpha) * zero_gain_radius * direction
    gain <- 0
  } else if (radius > 0 && independent_gain > 0) {
    if (length(target) == 1L) {
      solution <- scalar_minimum(local$design_factor[1, 1], abs(local$posterior_factor[1, 1]),
                                 working_weights, s, radius)
      x <- solution$x
      gain <- solution$gain
    } else {
      solution <- multivariate_minimum(local, working_weights, s, geometry, radius, independent_gain)
      x <- solution$point
      gain <- solution$gain
      residual <- solution$value
    }
  }

  zero_gain_witness <- if (zero_gain_feasible) {
    witness <- sign(geometry$alpha) * zero_gain_radius * direction
    encode_cross_covariance(local, weights, benchmark_se, witness)
  } else {
    # The cross-covariance itself is independent of s. Form it directly when
    # normalizing by a tiny benchmark error would overflow its radius.
    drop((unit * (geometry$alpha / geometry$scaled_norm)) * (L %*% direction))
  }
  worst_cross_cov <- encode_cross_covariance(local, weights, benchmark_se, x)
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

  unit <- binary_unit(max(abs(weights), benchmark_se))
  working_weights <- weights / unit
  s <- benchmark_se / unit
  geometry <- target_geometry(local, working_weights, s, target)
  variance <- geometry$variance
  target_sd <- geometry$sd
  benchmark_sd <- norm2(c(s, geometry$benchmark_coordinates))
  correlation <- inner(geometry$target_coordinates / target_sd,
                       geometry$benchmark_coordinates / benchmark_sd)
  independent_weight <- (correlation * target_sd) / benchmark_sd
  pivot <- which.max(abs(working_weights))
  knot <- target[pivot] / working_weights[pivot]
  has_knot <- is.finite(knot) && knot != 0
  contrast <- if (has_knot) benchmark_residual(target, working_weights, knot)
  risk <- function(loading, noise) {
    if (!all(is.finite(loading)) || !is.finite(noise)) return(list(sd = Inf))
    posterior <- posterior_coordinates(local, loading)
    # L' A' (t - lambda * w) = L^(-1) V (t - lambda * w).
    design <- drop(local$design_projection %*% posterior)
    cross_sd <- if (radius == 0 || noise == 0) 0 else
      sqrt(2 * radius) * sqrt(norm2(design)) * sqrt(noise)
    sd <- norm2(c(posterior, noise, cross_sd))
    list(sd = sd, design = design)
  }
  represented_risk <- function(coefficient) {
    risk(benchmark_residual(target, weights, coefficient), abs(coefficient) * benchmark_se)
  }
  coefficient <- 0
  if (independent_weight != 0 && radius < geometry$zero_gain_radius) {
    candidates <- c(independent_weight, 0)
    knot_sd <- if (has_knot) risk(contrast, abs(knot) * s)$sd else Inf
    near_knot <- knot_sd < target_sd / 2
    if (near_knot) {
      # Work on the scale of the contrast around the rounded knot. Adding
      # an offset to the knot first can round it away before risk is evaluated.
      contrast_coordinates <- posterior_coordinates(local, contrast)
      if (radius == 0) {
        offset <- (inner(geometry$benchmark_coordinates / benchmark_sd, contrast_coordinates) -
                     (knot * s) * (s / benchmark_sd)) / benchmark_sd
      } else {
        # The posterior SD alone bounds every improving displacement.
        bound <- (knot_sd + norm2(contrast_coordinates)) / norm2(geometry$benchmark_coordinates)
        objective <- function(fraction) {
          offset <- fraction * bound
          risk(contrast - offset * working_weights, abs(knot + offset) * s)$sd
        }
        optimum <- stats::optimize(objective, c(-1, 1), tol = 1e-12)
        offset <- bound * optimum$minimum
      }
      candidates <- c(candidates, knot, knot + offset)
    } else if (has_knot && all(anchor_residual(target, working_weights, pivot) == 0)) {
      # The continuous solution is quadratic between zero and the kink.
      relative_noise <- abs(knot) * s / target_sd
      overlap <- min(1, radius * norm2(local$design_projection %*%
                                       geometry$target_coordinates) / target_sd)
      fraction <- if (relative_noise <= overlap) {
        1
      } else if (!is.finite(relative_noise) || relative_noise * overlap >= 1) {
        0
      } else {
        denominator <- (1 - relative_noise)^2 + 2 * relative_noise * (1 - overlap)
        (1 - relative_noise * overlap) / denominator
      }
      candidates <- c(candidates, knot * fraction, knot)
    } else if (radius > 0) {
      objective <- function(fraction) {
        weight <- fraction * independent_weight
        risk(benchmark_residual(target, working_weights, weight), abs(weight) * s)$sd
      }
      optimum <- stats::optimize(objective, c(0, 2), tol = 1e-12)
      candidates <- c(candidates, independent_weight * c(optimum$minimum, 2))
    }
    candidates <- pmax(-.Machine$double.xmax, pmin(.Machine$double.xmax, candidates / unit))
    if (near_knot) candidates <- neighboring_coefficients(candidates)
    candidates <- unique(candidates[is.finite(candidates)])
    scores <- vapply(candidates, function(x) represented_risk(x)$sd, numeric(1))
    coefficient <- candidates[which.min(scores)]
  }

  local_target <- benchmark_residual(target, weights, coefficient)
  result <- risk(local_target, abs(coefficient) * benchmark_se)
  a <- result$design
  a_norm <- norm2(a)
  sd <- result$sd
  worst_cross_cov <- rep(0, length(target))
  if (coefficient != 0 && a_norm > 0) {
    x <- sign(coefficient) * radius * (a / a_norm)
    worst_cross_cov <- encode_cross_covariance(local, weights, benchmark_se, x)
  }
  names(worst_cross_cov) <- names(local_target) <- area_names
  center <- compensated_dot(c(local_target, coefficient), c(local$mean, benchmark))
  half_width <- central_normal_cutoff(level) * sd
  bounds <- interval_bounds(center, half_width)
  list(center = center, lower = bounds$lower, upper = bounds$upper,
       sd = sd, benchmark_weight = coefficient, worst_cross_cov = worst_cross_cov,
       local_variance = variance, level = level, half_width = half_width,
       local_target = local_target)
}
