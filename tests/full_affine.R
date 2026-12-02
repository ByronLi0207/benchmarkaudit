if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

affine_close <- function(actual, expected, tolerance = 1e-9) {
  stopifnot(isTRUE(all.equal(actual, expected, tolerance = tolerance, check.attributes = FALSE)))
}

local <- fit_local(.2, 0, matrix(2), matrix(1))
for (radius in c(0, .4, 1 - .Machine$double.eps, 1)) {
  interval <- full_affine_interval(local, .3, 1, 1, 1, radius)
  expected <- 1 / (.5 + 2 / (1 + radius))
  affine_close(interval$variance, expected)
  stopifnot(abs(interval$worst_cross_cov) <= radius + 1e-14)
}
cat("PASS full-affine scalar analytic solution and unit-radius boundary\n")

prior <- matrix(c(3, .7, .7, 2), 2)
design <- matrix(c(2, .4, .4, 1), 2)
areas <- c("A", "B")
prior_mean <- setNames(c(.5, -1), areas)
direct <- setNames(c(1, .25), areas)
local <- fit_local(direct, prior_mean, prior, design)
target <- setNames(c(1, 0), areas)
weights <- setNames(c(.8, .35), areas)
se <- .8
benchmark <- .4
radius <- .35
interval <- full_affine_interval(local, benchmark, weights, se, target, radius)
objective <- function(theta) {
  area_weights <- theta[1:2]
  benchmark_weight <- theta[3]
  residual <- area_weights + benchmark_weight * weights - target
  sampling <- drop(crossprod(area_weights, design %*% area_weights))
  drop(crossprod(residual, prior %*% residual)) + sampling + benchmark_weight^2 * se^2 +
    2 * radius * abs(benchmark_weight) * se * sqrt(sampling)
}
reference <- optim(c(0, 0, 0), objective, method = "BFGS", control = list(reltol = 1e-12))
stopifnot(reference$convergence == 0)
affine_close(interval$variance, reference$value)
affine_close(interval$variance, objective(c(interval$area_weights, interval$benchmark_weight)))
observed <- rbind(diag(2), weights)
sampling <- rbind(cbind(design, interval$worst_cross_cov), c(interval$worst_cross_cov, se^2))
cross <- drop(observed %*% prior %*% target)
posterior_variance <- drop(crossprod(target, prior %*% target)) -
  sum(cross * solve(observed %*% prior %*% t(observed) + sampling, cross))
audit <- benchmark_audit(local, weights, se, target, radius)
affine_close(interval$variance, posterior_variance)
affine_close(interval$variance, audit$local_variance * (1 - audit$guaranteed_gain))
affine_close(interval$center, sum(target * prior_mean) +
               sum(interval$area_weights * (direct - prior_mean)) +
               interval$benchmark_weight * (benchmark - sum(weights * prior_mean)))
stopifnot(identical(names(interval$area_weights), areas),
          identical(names(interval$worst_cross_cov), areas))
cat("PASS full-affine independent optimization, conditioning, center and area names\n")

independent <- full_affine_interval(local, benchmark, weights, se, target, 0)
conditioned <- update_benchmark(local, benchmark, weights, se, rep(0, 2))
affine_close(independent$center, sum(target * conditioned$mean))
affine_close(independent$variance, drop(crossprod(target, conditioned$cov %*% target)))
regional <- full_affine_interval(local, benchmark, rep(0, 2), se, target, 1)
stopifnot(regional$benchmark_weight == 0, regional$perspective == 0)
affine_close(regional$center, sum(target * local$mean))
local <- fit_local(c(0, 0), c(0, 0), diag(c(1, 4)), diag(c(2, 3)))
benchmark_only <- full_affine_interval(local, .3, c(1, 1), .5, c(1, 1), .9)
stopifnot(benchmark_only$perspective == 1, all(benchmark_only$area_weights == 0))
affine_close(benchmark_only$variance, 1 / (1 / 5 + 1 / .25))
cat("PASS full-affine independence and single-source endpoints\n")

local <- fit_local(2, .25, matrix(1), matrix(1))
reference <- full_affine_interval(local, 3, 10, 1, 1, .5)
for (multiplier in c(1e-155, 1e154)) {
  scaled <- full_affine_interval(local, 3 * multiplier, 10 * multiplier,
                                 multiplier, 1, .5)
  affine_close(scaled$center, reference$center)
  affine_close(scaled$sd, reference$sd)
  affine_close(scaled$benchmark_weight * multiplier, reference$benchmark_weight)
}
tiny <- full_affine_interval(local, 3, 10, 1, 1, .5, level = 1e-17)
stopifnot(tiny$half_width > 0)
affine_close(tiny$half_width / (sqrt(pi / 2) * tiny$sd * 1e-17), 1)
cat("PASS full-affine scale invariance and positive tiny-level half-width\n")

scalar <- fit_local(0, 0, matrix(30), matrix(1))
for (setup in list(c(weight = 4, se = 1e-16), c(weight = 128, se = 1e-14))) {
  weight <- setup[["weight"]]
  se <- setup[["se"]]
  interval <- full_affine_interval(scalar, weight, weight, se, 1, .95)
  expected_sd <- se / sqrt(weight^2 + se^2 / 30)
  stopifnot(interval$perspective == 1, interval$area_weights == 0)
  affine_close(interval$center, 1)
  affine_close(interval$sd / expected_sd, 1)
  affine_close(interval$worst_cross_cov / (se^2 / weight), 1)
}
interval <- full_affine_interval(scalar, 3, 3, 1e-16, 1, .95)
b <- interval$benchmark_weight
loading <- (1 - 2 * b) - b
u <- abs(b) * 1e-16
a <- max(0, (30 * loading - .95 * u) / 31)
expected_sd <- sqrt(30 * (loading - a)^2 + a^2 + u^2 + 2 * .95 * a * u)
affine_close(interval$area_weights / a, 1)
affine_close(interval$sd / expected_sd, 1)
pair <- fit_local(c(1, 2), c(0, 0), diag(2), diag(2))
interval <- full_affine_interval(pair, 1, c(1, 1), 1e-17, c(1, 1), 1)
stopifnot(interval$perspective == 1, all(interval$area_weights == 0))
affine_close(interval$center, 1)
affine_close(interval$sd / 1e-17, 1)
affine_close(interval$worst_cross_cov / (1e-34 / 2), c(1, 1))
cat("PASS full-affine very precise benchmark-only endpoints and covariance certificates\n")

epsilon <- .Machine$double.eps
interval <- full_affine_interval(pair, 1, c(1, 1), 1e-18, c(1, 1 + epsilon), 0)
# The continuous solution (1 + epsilon / 2) sits between two doubles. The
# minimum at a representable benchmark coefficient is attained with b = 1.
expected_variance <- epsilon^2 / 2 + 1e-36
affine_close(interval$variance / expected_variance, 1)
cat("PASS full-affine nearly parallel target retains a small independent contrast\n")

local <- fit_local(1, 2^55, matrix(2^110), matrix(1e-4))
regional <- full_affine_interval(local, 0, 0, 1, 1, .95)
affine_close(regional$center, (1 / 1e-4 + 2^-55) / (1 / 1e-4 + 2^-110))
cat("PASS full-affine center retains the direct estimate under extreme prior scaling\n")

design <- matrix(c(.201, -.2, -.2, .201), 2)
local <- fit_local(c(0, 0), c(0, 0), .1 * diag(2), design)
target <- c(3, 3)
weights <- c(3, 1)
se <- .02
interval <- full_affine_interval(local, 0, weights, se, target, 1)
conditioned <- update_benchmark(local, 0, weights, se, interval$worst_cross_cov)
affine_close(interval$variance, drop(crossprod(target, conditioned$cov %*% target)))
cat("PASS full-affine nearly singular unit-radius covariance round trip\n")

target <- c(1, 1 + 2 * epsilon)
se <- 1e-18
interval <- full_affine_interval(pair, 0, c(1, 1), se, target, 0)
loading <- target - interval$benchmark_weight
a <- interval$area_weights
actual_sd <- sqrt(sum((loading - a)^2) + sum(a^2) + (se * interval$benchmark_weight)^2)
optimal_sd <- sqrt(epsilon^2 + se^2)
stopifnot(interval$sd / actual_sd >= 1 - 1e-12,
          actual_sd / optimal_sd <= 1 + 1e-12,
          2 * pnorm(interval$half_width / actual_sd) - 1 >= .95 - 1e-12)
cat("PASS full-affine reported risk follows stored near-parallel coefficients\n")

benchmark_coefficient <- 6004799503160661
target <- c(2^54, benchmark_coefficient)
se <- 2^-60
radius <- .95
interval <- full_affine_interval(pair, 0, c(3, 1), se, target, radius)
b <- interval$benchmark_weight
# 2*b and the intermediate subtraction are exact in this range. Evaluating
# 3*b directly would round away the nonzero first loading.
loading <- c((target[1] - 2 * b) - b, target[2] - b)
a <- interval$area_weights
q <- sqrt(sum(a^2))
u <- abs(b) * se
actual_sd <- sqrt(sum((loading - a)^2) + q^2 + u^2 + 2 * radius * q * u)
stopifnot(interval$sd / actual_sd >= 1 - 1e-12,
          actual_sd < .72,
          2 * pnorm(interval$half_width / actual_sd) - 1 >= .95 - 1e-12)
cat("PASS full-affine large integer coefficients keep their actual coverage\n")

observations <- c(1e308, 1e308, -1e308, -1e308)
for (order in list(1:4, c(1, 3, 2, 4))) {
  local <- fit_local(observations[order], numeric(4), 1e4 * diag(4), diag(4))
  interval <- full_affine_interval(local, 0, numeric(4), 1, rep(1, 4), .95)
  stopifnot(is.finite(interval$center), interval$center == 0)
}
cat("PASS full-affine center is invariant to cancelling near-maximum observations\n")

local <- fit_local(0, 0, matrix(1), matrix(1))
interval <- full_affine_interval(local, .1, 1, 1e-18, 1, .95)
stopifnot(interval$center == .1, interval$half_width > 0,
          interval$lower == .1 - 2^-56, interval$upper == .1 + 2^-56)
cat("PASS full-affine interval bounds retain a width smaller than a center ulp\n")
