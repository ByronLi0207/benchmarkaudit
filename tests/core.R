if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

close_enough <- function(a, b, tolerance = 1e-9) {
  stopifnot(isTRUE(all.equal(a, b, tolerance = tolerance, check.attributes = FALSE)))
}

has_error <- function(expr, pattern) {
  error <- tryCatch({ force(expr); NULL }, error = identity)
  stopifnot(inherits(error, "error"), grepl(pattern, conditionMessage(error), fixed = TRUE))
}

failures <- character()
check <- function(name, fn) {
  tryCatch(
    { fn(); cat("PASS", name, "\n") },
    error = function(e) {
      failures <<- c(failures, name)
      cat("FAIL", name, "-", conditionMessage(e), "\n")
    }
  )
}

y <- c(11.3, 8.6)
mu <- c(10.0, 9.0)
T <- matrix(c(5, 1.2, 1.2, 3), 2)
D <- matrix(c(2, 0.35, 0.35, 1.4), 2)
w <- c(1, 1)
t <- c(1, 0.3)
s <- 2
z <- 20.4
L <- t(chol(D))
dot <- function(x, y) sum(x * y)
V <- solve(solve(T) + solve(D))
m <- drop(V %*% (solve(T, mu) + solve(D, y)))

check("non-diagonal local posterior agrees with the Gaussian information form", function() {
  fit <- fit_local(y, mu, T, D)
  close_enough(fit$mean, m)
  close_enough(fit$cov, V)
  close_enough(drop(fit$gain %*% (y - mu)), fit$mean - mu)
  close_enough(fit$gain %*% D, V)
})

check("dimensions, finiteness, symmetry, SPD and budget inputs are checked", function() {
  has_error(fit_local(y, 0, T, D), "prior_mean")
  has_error(fit_local(c(NA, 2), mu, T, D), "y")
  has_error(fit_local(y, mu, matrix(1, 2, 2), D), "prior_cov")
  has_error(fit_local(y, mu, T, matrix(c(2, 0, 0.1, 2), 2)), "design_cov")
  fit <- fit_local(y, mu, T, D)
  has_error(update_benchmark(fit, z, w, s, drop(L %*% c(s * 1.01, 0))), "cross_cov")
  has_error(update_benchmark(fit, z, w, 0, c(0, 0)), "benchmark_se")
  has_error(benchmark_audit(fit, w, s, c(0, 0), 0.8), "target")
  has_error(benchmark_audit(fit, w, s, t, 1.01), "radius")
  has_error(robust_interval(fit, z, w, s, t, 0.8, 1), "level")
})

check("joint posterior matches independent block conditioning", function() {
  fit <- fit_local(y, mu, T, D)
  cross <- drop(L %*% c(0.6, -0.25))
  joint <- update_benchmark(fit, z, w, s, cross)
  H <- rbind(diag(2), w)
  Ycov <- H %*% T %*% t(H) + rbind(cbind(D, cross), c(cross, s^2))
  XYcov <- T %*% t(H)
  close_enough(joint$mean, drop(mu + XYcov %*% solve(Ycov, c(y, z) - H %*% mu)))
  close_enough(joint$cov, T - XYcov %*% solve(Ycov, t(XYcov)))
})

check("deterministic duplicates preserve posterior and reject contradictions", function() {
  for (unit in c(1e-4, 1, 1e4)) {
    fit <- fit_local(unit * y, unit * mu, unit^2 * T, unit^2 * D)
    repeat_se <- sqrt(dot(w, D %*% w))
    cross <- drop(D %*% w)
    result <- update_benchmark(fit, unit * dot(w, y), w, unit * repeat_se, unit^2 * cross)
    close_enough(result$mean, fit$mean)
    close_enough(result$cov, fit$cov)
    has_error(update_benchmark(fit, unit * (dot(w, y) + 0.01), w, unit * repeat_se,
                               unit^2 * cross), "deterministic duplicate")
  }
})

check("an exact one-area duplicate remains the worst case at radius one", function() {
  fit <- fit_local(2, 0, matrix(0.3), matrix(0.1))
  weight <- 0.3
  se <- weight * sqrt(0.1)
  audit <- benchmark_audit(fit, weight, se, 1, 1)
  stopifnot(audit$zero_gain_feasible)
  close_enough(audit$zero_gain_radius, 1)
  close_enough(audit$guaranteed_gain, 0)
  posterior <- update_benchmark(fit, 2 * weight, weight, se, audit$worst_cross_cov)
  stopifnot(posterior$duplicate)
  close_enough(robust_interval(fit, 2 * weight, weight, se, 1, 1)$benchmark_weight, 0)
})

check("a near-duplicate with positive innovation noise remains a valid benchmark", function() {
  fit <- fit_local(y, mu, T, D)
  exact_se <- sqrt(dot(w, D %*% w))
  noisy_se <- exact_se * (1 + 8e-15)
  result <- update_benchmark(fit, dot(w, y) + 1e-7, w, noisy_se, drop(D %*% w))
  stopifnot(result$innovation_variance > 0, !result$duplicate)
  close_enough(result$mean, fit$mean)
  close_enough(result$cov, fit$cov)
})

check("a different boundary benchmark can provide an exact observation", function() {
  fit <- fit_local(y, mu, T, D)
  repeat_se <- sqrt(dot(w, D %*% w))
  cross <- drop(0.8 * (D %*% w))
  result <- update_benchmark(fit, z, w, 0.8 * repeat_se, cross)
  close_enough(dot(w, result$mean), (z - 0.8 * dot(w, y)) / 0.2)
  stopifnot(abs(dot(w, result$cov %*% w)) < 1e-12)
  stopifnot(min(eigen(result$cov, symmetric = TRUE, only.values = TRUE)$values) > -1e-12)
})

check("correlated boundary survives whitening roundoff within matrix precision", function() {
  narrow <- matrix(c(1, 1, 1, 1 + 1e-8), 2)
  fit <- fit_local(y, mu, T, narrow)
  cross <- drop(t(chol(narrow)) %*% c(0.6, 0.8))
  result <- update_benchmark(fit, z, w, 1, cross)
  loading <- w - solve(narrow, cross)
  close_enough(dot(loading, result$mean), z - dot(w - loading, y), tolerance = 2e-7)
  stopifnot(result$overlap == 1, !result$duplicate)
})

check("sharp audit agrees with brute force and returns feasible attaining covariance", function() {
  fit <- fit_local(y, mu, T, D)
  v <- dot(t, V %*% t)
  radius <- 0.54
  audit <- benchmark_audit(fit, w, s, t, radius)
  angle <- seq(0, 2 * pi, length.out = 1001)
  grid <- as.matrix(expand.grid(scale = seq(0, radius, length.out = 101), angle = angle))
  x <- rbind(grid[, 1] * cos(grid[, 2]), grid[, 1] * sin(grid[, 2]))
  d <- w - solve(D, L %*% x * s)
  improvement <- drop(crossprod(t, V %*% d))^2 /
    (v * (colSums(d * (V %*% d)) + s^2 * (1 - colSums(x^2))))
  close_enough(audit$local_variance, v)
  stopifnot(min(improvement) - audit$guaranteed_gain > -1e-9,
            min(improvement) - audit$guaranteed_gain < 1e-5)
  stopifnot(sqrt(sum(solve(L, audit$worst_cross_cov / s)^2)) <= radius + 1e-9)
  result <- update_benchmark(fit, z, w, s, audit$worst_cross_cov)
  close_enough((v - dot(t, result$cov %*% t)) / v, audit$guaranteed_gain)
})

check("zero-gain witness, unattainable threshold, and zero-budget endpoint", function() {
  fit <- fit_local(y, mu, T, D)
  v <- dot(t, V %*% t)
  alpha <- dot(t, V %*% w)
  expected <- abs(alpha) / (s * sqrt(dot(V %*% t, solve(D, V %*% t))))
  audit <- benchmark_audit(fit, w, s, t, 1)
  close_enough(audit$zero_gain_radius, expected)
  close_enough(audit$guaranteed_gain, 0)
  result <- update_benchmark(fit, z, w, s, audit$zero_gain_witness)
  close_enough(dot(t, result$cov %*% t), v)
  close_enough(dot(t, result$mean), dot(t, fit$mean))
  tiny_benchmark <- benchmark_audit(fit, w, 0.25, t, 1)
  stopifnot(tiny_benchmark$zero_gain_radius > 1, tiny_benchmark$guaranteed_gain > 0)
  tiny_result <- update_benchmark(fit, z, w, 0.25, tiny_benchmark$worst_cross_cov)
  close_enough((v - dot(t, tiny_result$cov %*% t)) / v, tiny_benchmark$guaranteed_gain)
  no_overlap <- benchmark_audit(fit, w, s, t, 0)
  close_enough(no_overlap$guaranteed_gain, alpha^2 / ((s^2 + dot(w, V %*% w)) * v))
  close_enough(no_overlap$guaranteed_gain, no_overlap$independent_gain)
  close_enough(no_overlap$worst_cross_cov, c(0, 0))
  diagonal <- fit_local(y, mu, diag(2), diag(2))
  contrast <- benchmark_audit(diagonal, w, s, c(1, -1), 0)
  close_enough(contrast$zero_gain_radius, 0)
  close_enough(contrast$guaranteed_gain, 0)
})

check("budget-only interval matches the joint interval at zero overlap", function() {
  fit <- fit_local(y, mu, T, D)
  joint <- update_benchmark(fit, z, w, s, c(0, 0))
  R <- robust_interval(fit, z, w, s, t, 0)
  close_enough(R$center, dot(t, joint$mean))
  close_enough(R$sd^2, dot(t, joint$cov %*% t))
  close_enough(R$upper - R$center, stats::qnorm(0.975) * R$sd)
})

check("budget-only minimax cap is tight, with signed targets and verified coverage", function() {
  fit <- fit_local(y, mu, T, D)
  radius <- 0.53
  target <- -t
  robust <- robust_interval(fit, z, w, s, target, radius)
  lam <- robust$benchmark_weight
  local_gain <- T %*% solve(T + D)
  a <- drop(crossprod(local_gain, target - lam * w))
  prior_loading <- a + lam * w - target
  sigma <- function(coefficient, cross) {
    loading <- drop(crossprod(local_gain, target - coefficient * w))
    prior_direction <- loading + coefficient * w - target
    dot(prior_direction, T %*% prior_direction) + dot(loading, D %*% loading) +
      coefficient^2 * s^2 + 2 * coefficient * dot(loading, cross)
  }
  stopifnot(lam < 0,
            sqrt(sum(solve(L, robust$worst_cross_cov / s)^2)) <= radius + 1e-10,
            dot(lam * a, robust$worst_cross_cov) > 0,
            robust$sd^2 < robust$local_variance)
  close_enough(robust$sd^2, sigma(lam, robust$worst_cross_cov))
  candidate <- seq(0, 2 * dot(target, V %*% w) / (s^2 + dot(w, V %*% w)),
                   length.out = 1501)
  worst <- vapply(candidate, function(coefficient) {
    loading <- drop(crossprod(local_gain, target - coefficient * w))
    sigma(coefficient, c(0, 0)) +
      2 * s * radius * abs(coefficient) * sqrt(dot(loading, D %*% loading))
  }, numeric(1))
  stopifnot(min(worst) - robust$sd^2 > -1e-8, min(worst) - robust$sd^2 < 1e-5)

  set.seed(20261202)
  runs <- 20000L
  centered_theta <- t(chol(T)) %*% matrix(rnorm(2L * runs), 2)
  x <- solve(L, robust$worst_cross_cov / s)
  errors <- matrix(rnorm(2L * runs), 2)
  benchmark_error <- s * (drop(crossprod(x, errors)) + sqrt(1 - sum(x^2)) * rnorm(runs))
  error <- drop(crossprod(prior_loading, centered_theta)) +
    drop(crossprod(a, L %*% errors)) + lam * benchmark_error
  coverage <- mean(abs(error) <= (robust$upper - robust$center))
  stopifnot(abs(coverage - 0.95) < 0.007)
})

check("the robust weight switches to zero at the sharp oracle threshold", function() {
  fit <- fit_local(y, mu, T, D)
  alpha <- dot(t, V %*% w)
  limit <- abs(alpha) / (s * sqrt(dot(V %*% t, solve(D, V %*% t))))
  active <- robust_interval(fit, z, w, s, t, 0.8 * limit)
  inactive <- robust_interval(fit, z, w, s, t, 1)
  stopifnot(active$benchmark_weight > 0, abs(limit) < 1)
  close_enough(inactive$benchmark_weight, 0)
  close_enough(inactive$center, dot(t, fit$mean))
  close_enough(inactive$sd^2, dot(t, V %*% t))
})

check("scalar gain floors remain sharp near the unit-overlap singularity", function() {
  fit <- fit_local(0, 0, matrix(1), matrix(1))
  for (pair in list(c(1 + 1e-14, 1), c(1, 1 - 1e-13))) {
    w <- pair[1]
    s <- pair[2]
    audit <- benchmark_audit(fit, w, s, 1, 1)
    exact <- ((w - s) * (w + s)) / (w^2 + s^2)
    stopifnot(audit$guaranteed_gain > 0, audit$guaranteed_gain <= audit$independent_gain)
    stopifnot(abs(audit$guaranteed_gain / exact - 1) < 1e-10)
    stopifnot(abs(audit$worst_cross_cov / (s * (s / w)) - 1) < 1e-14)
  }
})

check("local square-root covariance preserves tiny positive contrasts", function() {
  h <- 2^-22
  M <- function(a) matrix(c(1, 1 + a, 1 + a, (1 + a)^2 + h^2), 2)
  fit <- fit_local(c(0, 0), c(0, 0), M(h), M(-h))
  target <- c(-1, 1)
  tiny <- h^2 / 2
  stopifnot(abs(dot(target, fit$cov %*% target) / tiny - 1) < 0.005)
  stopifnot(abs(benchmark_audit(fit, c(1, 1), 1, target, .5)$local_variance / tiny - 1) < 1e-5)

  epsilon <- 2^-55
  spare <- 2^-50
  b <- 5 / 16
  a <- b^2
  prior <- diag(c(1, epsilon))
  design <- matrix(c(a, b, b, 1 + spare), 2)
  fit <- fit_local(1:2, c(0, 0), prior, design)
  exact <- (a * (epsilon + spare) + 2 * b * epsilon +
            epsilon * (1 + (1 + a) * spare)) /
    (1 + (1 + a) * (epsilon + spare))
  stopifnot(abs(sum(fit$cov) / exact - 1) < 1e-3)
})

check("symmetrization preserves integer and subnormal covariance inputs", function() {
  fit <- fit_local(1, 0, matrix(1), matrix(1200000000L))
  close_enough(fit$cov[1, 1], 1200000000 / 1200000001)
  tiny <- .Machine$double.xmin * .Machine$double.eps
  fit <- fit_local(1, 0, matrix(1), matrix(tiny))
  stopifnot(fit$cov[1, 1] == tiny)
})

check("representably positive innovation noise is not a deterministic duplicate", function() {
  fit <- fit_local(2, 0, matrix(1), matrix(1))
  for (s in c(1 + .Machine$double.eps, 1 + 1e-15)) {
    exact <- (s - 1) * (s + 1)
    observed <- 2 + sqrt(exact)
    result <- update_benchmark(fit, observed, 1, s, 1)
    stopifnot(!result$duplicate, abs(result$innovation_variance / exact - 1) < 1e-14)
    close_enough(result$mean, fit$mean)
    close_enough(result$cov, fit$cov)
  }
})

check("the exact 15-8-17 Schur boundary yields the tiny noiseless loading", function() {
  fit <- fit_local(c(0, 0), c(0, 0), diag(2), diag(2))
  delta <- 2^-24
  cross <- c(15, 8)
  result <- update_benchmark(fit, delta, cross + c(delta, 0), 17, cross)
  stopifnot(!result$duplicate, result$overlap == 1, abs(result$cov[1, 1]) < 1e-28)
  close_enough(result$mean[1], 1)
})

check("a distinguishably negative Schur complement is rejected at mixed scales", function() {
  fit <- fit_local(c(0, 0), c(0, 0), diag(2), diag(c(1, 2^-40)))
  has_error(update_benchmark(fit, 1, c(1, 1), 1, c(0, 2^-20 * (1 + 2^-30))),
            "cross_cov")
  fit <- fit_local(1, 0, matrix(1), matrix(1))
  has_error(update_benchmark(fit, 1, 1, 1 - .Machine$double.eps / 2, 1), "cross_cov")
})

check("named inputs enforce one area order and retain output names", function() {
  labels <- c("A", "B")
  named_y <- setNames(y, labels)
  named_mu <- setNames(mu, labels)
  named_D <- D
  dimnames(named_D) <- list(labels, labels)
  fit <- fit_local(named_y, named_mu, T, named_D)
  stopifnot(identical(names(fit$mean), labels),
            identical(dimnames(fit$cov), list(labels, labels)),
            identical(dimnames(fit$gain), list(labels, labels)))
  aligned <- update_benchmark(fit, z, setNames(w, labels), s, setNames(c(0, 0), labels))
  stopifnot(identical(names(aligned$mean), labels),
            identical(dimnames(aligned$cov), list(labels, labels)))
  has_error(fit_local(named_y, rev(named_mu), T, named_D), "area names")
  wrong_D <- named_D[, 2:1]
  has_error(fit_local(named_y, named_mu, T, wrong_D), "area names")
  has_error(update_benchmark(fit, z, setNames(w, rev(labels)), s, c(0, 0)), "area names")
  has_error(update_benchmark(fit, z, w, s, setNames(c(0, 0), rev(labels))), "area names")
  has_error(benchmark_audit(fit, w, s, setNames(t, rev(labels)), .5), "area names")
  has_error(fit_local(setNames(y, c("A", "A")), mu, T, D), "area names")
  result <- benchmark_audit(fit, w, s, t, .5)
  stopifnot(identical(names(result$worst_cross_cov), labels),
            identical(names(result$zero_gain_witness), labels))
})

check("scalar fractional gain is invariant to nonzero target scaling", function() {
  fit <- fit_local(0, 0, matrix(2), matrix(3))
  for (radius in c(0.3, 1)) {
    unit <- benchmark_audit(fit, 2, 1, 1, radius)
    scaled <- benchmark_audit(fit, 2, 1, -7, radius)
    close_enough(unit$guaranteed_gain, scaled$guaranteed_gain)
    close_enough(unit$worst_cross_cov, scaled$worst_cross_cov)
  }
})

check("unit-radius diagonal witnesses are representably feasible", function() {
  design <- diag(c(.02, .12))
  prior <- matrix(c(2, .4, .4, 1.4), 2)
  fit <- fit_local(c(0, 0), c(0, 0), prior, design)
  weights <- c(.7, -1)
  target <- c(1, 1)
  audit <- benchmark_audit(fit, weights, .1, target, 1)
  updated <- update_benchmark(fit, 0, weights, .1, audit$worst_cross_cov)
  achieved <- 1 - dot(target, updated$cov %*% target) / audit$local_variance
  close_enough(achieved, audit$guaranteed_gain)
})

check("the multivariate audit resolves a nearly singular scalar subproblem", function() {
  fit <- fit_local(c(0, 0), c(0, 0), diag(2), diag(2))
  for (pair in list(c(1 + 1e-14, 1), c(1, 1 - 1e-13))) {
    w <- pair[1]
    s <- pair[2]
    audit <- benchmark_audit(fit, c(w, 0), s, c(1, 0), 1)
    exact <- ((w - s) * (w + s)) / (w^2 + s^2)
    stopifnot(audit$guaranteed_gain > 0, audit$guaranteed_gain <= audit$independent_gain)
    stopifnot(abs(audit$guaranteed_gain / exact - 1) < 0.01)
  }
})

check("older saved fits are usable by all benchmark functions", function() {
  fit <- fit_local(y, mu, T, D)
  gain <- T %*% solve(T + D)
  legacy <- structure(list(y = y, prior_mean = mu, prior_cov = T, design_cov = D,
                           mean = drop(mu + gain %*% (y - mu)), cov = gain %*% D,
                           gain = gain, design_factor = chol(D), sum_factor = chol(T + D)),
                      class = "benchmarkaudit_local")
  legacy <- unserialize(serialize(legacy, NULL))
  stopifnot(identical(update_benchmark(legacy, z, w, s, c(0, 0)),
                      update_benchmark(fit, z, w, s, c(0, 0))),
            identical(benchmark_audit(legacy, w, s, t, .5), benchmark_audit(fit, w, s, t, .5)),
            identical(robust_interval(legacy, z, w, s, t, .5),
                      robust_interval(fit, z, w, s, t, .5)))
})

check("exact diagonal sampling boundaries provide noiseless observations", function() {
  one <- fit_local(0, 0, matrix(1), matrix(625))
  result <- update_benchmark(one, 18, 1, 7, 175)
  stopifnot(!result$duplicate, result$overlap == 1, result$cov[1, 1] < 1e-28)
  close_enough(result$mean, 25)

  zeros <- numeric(7)
  seven <- fit_local(zeros, zeros, diag(7), 847 * diag(7))
  loading <- rep(1 - 11 / 847, 7)
  result <- update_benchmark(seven, 1, rep(1, 7), 1, rep(11, 7))
  stopifnot(!result$duplicate, result$overlap == 1,
            abs(dot(loading, result$cov %*% loading)) < 1e-14)
  close_enough(dot(loading, result$mean), 1)
})

check("an exact correlated boundary preserves a small noiseless loading", function() {
  design <- matrix(c(2, 2, 2, 9), 2)
  fit <- fit_local(numeric(2), numeric(2), design, design)
  delta <- 2^-26
  result <- update_benchmark(fit, delta, c(delta, 1), 3, design[, 2])
  stopifnot(!result$duplicate, result$overlap == 1, result$cov[1, 1] < 1e-28)
  close_enough(result$mean[1], 1)
})

check("a one-ulp noiseless loading is distinct from an exact duplicate", function() {
  fit <- fit_local(0, 0, matrix(1), matrix(1))
  delta <- .Machine$double.eps
  result <- update_benchmark(fit, delta, 1 + delta, 1, 1)
  stopifnot(!result$duplicate, result$cov[1, 1] < 1e-28)
  close_enough(result$mean, 1)
})

check("sampling noise below one ulp survives near a unit overlap", function() {
  fit <- fit_local(numeric(2), numeric(2), diag(2), diag(2))
  cross <- c(1 - 2^-53, 1.4e-8)
  noise <- (1 - cross[1]) * (1 + cross[1]) - cross[2]^2
  loading <- c(1, 0) - cross
  exact <- 0.5 * (noise + 0.5 * loading[1]^2) / (noise + 0.5 * sum(loading^2))
  result <- update_benchmark(fit, 0, c(1, 0), 1, cross)
  stopifnot(!result$duplicate, abs(result$cov[2, 2] / exact - 1) < 1e-12)
})

check("near-duplication retains a sub-ulp positive sampling variance", function() {
  fit <- fit_local(numeric(4), numeric(4), diag(4), diag(4))
  weights <- rep(0.5, 4)
  cross <- weights - c(2^-54, 0, 0, 0)
  expected <- 2^-54 - 2^-109
  result <- update_benchmark(fit, 0, weights, 1, cross)
  stopifnot(!result$duplicate, abs(result$innovation_variance / expected - 1) < 1e-14)
})

check("budget intervals are invariant to benchmark units across exponent scales", function() {
  fit <- fit_local(1, 0, matrix(1), matrix(1))
  for (radius in c(0, 0.2)) {
    baseline <- robust_interval(fit, 3, 3, 1, 1, radius)
    for (multiplier in 2^c(-515, 511)) {
      interval <- robust_interval(fit, 3 * multiplier, 3 * multiplier, multiplier, 1, radius)
      close_enough(c(interval$center, interval$sd, interval$benchmark_weight * multiplier),
                   c(baseline$center, baseline$sd, baseline$benchmark_weight))
    }
  }
  interval <- robust_interval(fit, 1e155, 1e155, 1e154, 1, 0)
  close_enough(interval$sd, 1 / sqrt(102))
})

check("known covariance and its exact duplicate convention survive benchmark unit changes", function() {
  fit <- fit_local(1, 0, matrix(1), matrix(1))
  baseline <- update_benchmark(fit, 3, 3, 1, 0.25)
  for (multiplier in 2^c(-600, 600)) {
    result <- update_benchmark(fit, 3 * multiplier, 3 * multiplier, multiplier, 0.25 * multiplier)
    close_enough(c(result$mean, result$cov, result$overlap, result$innovation / multiplier),
                 c(baseline$mean, baseline$cov, baseline$overlap, baseline$innovation))
    repeat_update <- update_benchmark(fit, multiplier, multiplier, multiplier, multiplier)
    stopifnot(repeat_update$duplicate)
  }
})

check("duplicate checks retain cancellation near the numeric limit", function() {
  fit <- fit_local(c(1.7e308, -1.7e308), numeric(2), diag(2), .25 * diag(2))
  weights <- c(1.5, 1.5)
  cross <- c(.375, .375)
  se <- sqrt(1.125)
  result <- update_benchmark(fit, 0, weights, se, cross)
  stopifnot(result$duplicate, identical(result$mean, fit$mean))
})

check("a finite benchmark cannot duplicate a weighted total beyond the numeric limit", function() {
  fit <- fit_local(rep(1e308, 2), numeric(2), diag(2), .25 * diag(2))
  has_error(update_benchmark(fit, 0, c(1, 1), sqrt(.5), c(.25, .25)), "inconsistent")
})

check("tiny positive Gaussian coverage levels have a positive half-width", function() {
  fit <- fit_local(0, 0, matrix(1), matrix(1))
  interval <- robust_interval(fit, 0, 0, 1, 1, 0, level = 1e-17)
  expected <- sqrt(pi / 2) * 1e-17 / sqrt(2)
  stopifnot(interval$half_width > 0, abs(interval$half_width / expected - 1) < 1e-14)
})

check("local posterior retains the observed mean with overwhelming observation precision", function() {
  fit <- fit_local(1, 2^55, matrix(2^110), matrix(1e-4))
  expected <- (1 / 1e-4 + 2^-55) / (1 / 1e-4 + 2^-110)
  close_enough(fit$mean, expected, tolerance = 1e-14)
})

check("a noiseless update retains an innovation smaller than the observation units", function() {
  eps <- .Machine$double.eps
  fit <- fit_local(c(1 + eps, 1), numeric(2), diag(2), diag(2))
  result <- update_benchmark(fit, 7 + 4 * eps, c(3 + 2 * eps, 4), 5, c(3, 4))
  stopifnot(!result$duplicate, result$cov[1, 1] < 1e-28)
  close_enough(result$mean, c(.5, .5), tolerance = 1e-14)
})

check("the restricted interval finds the optimum at a precise benchmark kink", function() {
  fit <- fit_local(0, 0, matrix(1), matrix(1))
  exact <- robust_interval(fit, 1, 1, 1e-12, 1, .95)
  stopifnot(exact$benchmark_weight == 1, exact$center == 1,
            abs(exact$sd / 1e-12 - 1) < 1e-14)

  fit <- fit_local(0, 0, matrix(1e8), matrix(1e8))
  # The binary64 reciprocal of 161 differs from the rational reciprocal.
  exact <- robust_interval(fit, 161, 161, 1e-12, 1, .95)
  loading <- 39 * 2^-59
  noise <- 1e-12 / 161
  expected <- sqrt(5e7 * loading^2 + noise^2 + 2 * .95 * 5000 * loading * noise)
  stopifnot(exact$benchmark_weight == 1 / 161, exact$center == 1 - 2^-53,
            exact$local_target == loading, abs(exact$sd / expected - 1) < 1e-14)

  prior <- 1e-6
  design <- 500
  se <- 1e-7
  radius <- .7
  fit <- fit_local(0, 0, matrix(prior), matrix(design))
  near <- robust_interval(fit, 1, 1, se, 1, radius)
  v <- 1 / (1 / prior + 1 / design)
  h <- radius * se * v / sqrt(design)
  coefficient <- (v - h) / (v + se^2 - 2 * h)
  expected <- sqrt(v * (1 - coefficient)^2 + (se * coefficient)^2 +
                     2 * h * coefficient * (1 - coefficient))
  stopifnot(coefficient < 1, abs(near$sd / expected - 1) < 1e-12)
})

check("correlated unit-radius witnesses round-trip through the benchmark update", function() {
  design <- matrix(c(.201, -.2, -.2, .201), 2)
  fit <- fit_local(numeric(2), numeric(2), .1 * diag(2), design)
  weights <- c(3, 1)
  target <- c(3, 3)
  se <- .02
  audit <- benchmark_audit(fit, weights, se, target, 1)
  interval <- robust_interval(fit, 0, weights, se, target, 1)
  audit_joint <- update_benchmark(fit, 0, weights, se, audit$worst_cross_cov)
  interval_joint <- update_benchmark(fit, 0, weights, se, interval$worst_cross_cov)
  stopifnot(is.finite(audit_joint$innovation_variance), audit_joint$overlap <= 1,
            is.finite(interval_joint$innovation_variance), interval_joint$overlap <= 1)
  achieved <- 1 - dot(target, audit_joint$cov %*% target) / audit$local_variance
  close_enough(achieved, audit$guaranteed_gain, tolerance = 1e-12)
})

check("a materially negative correlated sampling Schur complement is rejected", function() {
  design <- matrix(c(1, 1, 1, 1 + 2^-40), 2)
  fit <- fit_local(numeric(2), numeric(2), diag(2), design)
  cross <- c(.6, .6 + .8 * 2^-20) * (1 + 2^-28)
  # The Cholesky factor is exactly [[1,1],[0,2^-20]] in this design.
  exact <- 1 - (cross[1]^2 + (diff(cross) * 2^20)^2)
  stopifnot(exact < -7e-9)
  has_error(update_benchmark(fit, 0, numeric(2), 1, cross), "cross_cov")
})

check("benchmark centers remain finite when the normalized observation overflows", function() {
  fit <- fit_local(numeric(2), numeric(2), diag(2), diag(2))
  s <- 1e-308
  weights <- rep(s, 2)
  target <- c(1, -1 + 1e-8)
  update <- update_benchmark(fit, 4, weights, s, numeric(2))
  interval <- robust_interval(fit, 4, weights, s, target, 0)
  close_enough(s * update$mean, c(1, 1), tolerance = 1e-14)
  stopifnot(abs((s * interval$center) / sum(target) - 1) < 5e-8)

  interval <- robust_interval(fit, 4, weights, s, c(1, 0), 0)
  close_enough(s * interval$center, 1, tolerance = 1e-14)

  scalar <- fit_local(0, 0, matrix(1), matrix(1))
  interval <- robust_interval(scalar, 1e200, 1e-150, 1, 1e-150, 0)
  stopifnot(abs(interval$center / .5e-100 - 1) < 1e-14)
})

check("a large ancillary benchmark preserves the local posterior", function() {
  fit <- fit_local(1, 0, matrix(1), matrix(1))
  update <- update_benchmark(fit, 1e200, 0, 1e-150, 0)
  close_enough(update$mean, fit$mean)
  close_enough(update$cov, fit$cov)
  stopifnot(update$innovation == 1e200, abs(update$innovation_variance / 1e-300 - 1) < 1e-14)
})

check("an exact rounded aggregate is a feasible zero-gain witness at radius one", function() {
  fit <- fit_local(numeric(2), numeric(2), diag(2), diag(2))
  audit <- benchmark_audit(fit, c(.1, 0), .1, c(1, 0), 1)
  stopifnot(audit$zero_gain_feasible, audit$zero_gain_radius == 1,
            audit$guaranteed_gain == 0, identical(audit$worst_cross_cov, c(.1, 0)))
  update <- update_benchmark(fit, 0, c(.1, 0), .1, audit$worst_cross_cov)
  stopifnot(update$duplicate)
})

check("direct target variance retains noise below the precision of a dense covariance", function() {
  fit <- fit_local(numeric(2), numeric(2), diag(2), diag(2))
  weights <- c(1, 2)
  for (s in c(1e-9, 1e-150)) {
    update <- update_benchmark(fit, 0, weights, s, numeric(2), target = weights)
    expected <- s^2 / (1 + s^2 / 2.5)
    stopifnot(abs(update$target_variance / expected - 1) < 1e-14)
  }
})

check("gain audits handle very small positive benchmark error scales", function() {
  fit <- fit_local(c(1, 2), numeric(2), diag(2), diag(2))
  for (s in c(1e-155, 1e-170, 1e-300, 1e-309, 2^-1074)) {
    audit <- benchmark_audit(fit, c(1, 1), s, c(1, 1), .5)
    close_enough(audit$guaranteed_gain, 1, tolerance = 1e-14)
    close_enough(audit$zero_gain_witness, c(1, 1), tolerance = 1e-14)
    stopifnot(audit$guaranteed_gain <= audit$independent_gain, audit$independent_gain <= 1)
  }
})

check("near-proportional minimax widths resolve the narrow search region", function() {
  fit <- fit_local(c(1, 2), numeric(2), diag(2), diag(2))
  delta <- 1e-8
  target <- c(1, 1 + delta)
  s <- 2 * delta
  radius <- .95
  result <- robust_interval(fit, 3, c(1, 1), s, target, radius)
  # Span the neighborhood on the scale of the contrast, independent of the solver.
  reference <- function(z) {
    w <- 1 + delta * z
    loading <- target - w
    sqrt(sum(loading^2) / 2 + (w * s)^2 + abs(w) * s * radius * sqrt(sum(loading^2)))
  }
  optimal <- optimize(reference, c(-.5, 1.5), tol = 1e-10)$objective
  stopifnot(abs(result$sd / optimal - 1) < 1e-8)
})

check("restricted centers accumulate cancelling products beyond the double range", function() {
  for (values in list(c(1e308, 1e308, -1e308, -1e308, 6),
                      c(1e308, -1e308, 1e308, -1e308, 6))) {
    fit <- fit_local(values, numeric(5), 1e4 * diag(5), diag(5))
    for (scale in c(1, 1e100)) {
      target <- c(rep(scale, 4), 1)
      interval <- robust_interval(fit, 0, numeric(5), 1, target, .95)
      stopifnot(is.finite(interval$center))
      close_enough(interval$center, fit$mean[5], tolerance = 1e-14)
    }
  }
})

check("a nearly aligned independent restricted rule chooses the closest useful double", function() {
  fit <- fit_local(numeric(2), numeric(2), diag(2), diag(2))
  eps <- .Machine$double.eps
  s <- 1e-18
  interval <- robust_interval(fit, 0, c(1, 1), s, c(1, 1 + 2 * eps), 0)
  expected <- sqrt(eps^2 + ((1 + eps) * s)^2)
  coverage <- 2 * pnorm(interval$half_width / expected) - 1
  stopifnot(interval$benchmark_weight == 1 + eps,
            identical(interval$local_target, c(-eps, eps)),
            abs(interval$sd / expected - 1) < 1e-14,
            abs(coverage - .95) < 1e-14)
})

check("restricted risk and center retain the exact residual of rounded coefficients", function() {
  fit <- fit_local(c(2, 0), numeric(2), diag(2), diag(2))
  coefficient <- 6004799503160661
  s <- 2^-60
  radius <- .95
  interval <- robust_interval(fit, 0, c(3, 1), s, c(2^54, coefficient), radius)
  # As integers 3 * coefficient is 2^54 - 1, although R rounds that
  # product to 2^54. The rule retains one unit of the first local estimate.
  noise <- coefficient * s
  expected <- sqrt(.5 + noise^2 + radius * noise)
  independent_sd <- sqrt(.5 + noise^2)
  witness_sd <- sqrt(.5 + noise^2 + coefficient * interval$worst_cross_cov[1])
  coverage <- 2 * pnorm(interval$half_width / witness_sd) - 1
  stopifnot(interval$benchmark_weight == coefficient,
            identical(interval$local_target, c(1, 0)),
            abs(interval$center / fit$mean[1] - 1) < 1e-14,
            abs(interval$sd / expected - 1) < 1e-14,
            abs(coverage - .95) < 1e-14,
            2 * pnorm(interval$half_width / independent_sd) - 1 >= .95)

  interval <- robust_interval(fit, 0, c(3, 1), 1e-18, c(1, 1 / 3), .95)
  # The binary64 reciprocal of 3 leaves the exact contrast (2^-54, 0).
  noise <- (1 / 3) * 1e-18
  expected <- sqrt(2^-109 + noise^2 + .95 * noise * 2^-54)
  stopifnot(interval$benchmark_weight == 1 / 3,
            abs(interval$center / (2^-54 * fit$mean[1]) - 1) < 1e-14,
            abs(interval$sd / expected - 1) < 1e-14)
})

check("a precise independent benchmark retains its scalar conditional center", function() {
  fit <- fit_local(2, 0, matrix(1), matrix(1))
  result <- update_benchmark(fit, .1, 1, 1e-18, 0, target = 1)
  stopifnot(result$mean == .1, abs(result$target_variance / 1e-36 - 1) < 1e-14)
})

check("restricted interval bounds retain a width smaller than a center ulp", function() {
  fit <- fit_local(0, 0, matrix(1), matrix(1))
  for (benchmark in c(-.1, .1)) {
    interval <- robust_interval(fit, benchmark, 1, 1e-18, 1, .95)
    spacing <- 2^-56
    stopifnot(interval$center == benchmark, 0 < interval$half_width, interval$half_width < spacing,
              interval$lower == benchmark - spacing, interval$upper == benchmark + spacing)
    coverage <- pnorm((interval$upper - interval$center) / interval$sd) -
      pnorm((interval$lower - interval$center) / interval$sd)
    stopifnot(coverage >= .95)
  }
  ordinary <- robust_interval(fit, 0, 1, 1, 1, .95)
  stopifnot(ordinary$lower == -ordinary$half_width, ordinary$upper == ordinary$half_width)
})

if (length(failures)) {
  stop(length(failures), " failed check(s): ", paste(failures, collapse = "; "), call. = FALSE)
}
