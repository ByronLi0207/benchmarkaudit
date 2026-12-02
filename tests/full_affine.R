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
for (setup in list(c(weight = 3, se = 1e-16), c(weight = 100, se = 1e-14))) {
  weight <- setup[["weight"]]
  se <- setup[["se"]]
  interval <- full_affine_interval(scalar, weight, weight, se, 1, .95)
  expected_sd <- se / sqrt(weight^2 + se^2 / 30)
  stopifnot(interval$perspective == 1, interval$area_weights == 0)
  affine_close(interval$center, 1)
  affine_close(interval$sd / expected_sd, 1)
  affine_close(interval$worst_cross_cov / (se^2 / weight), 1)
}
pair <- fit_local(c(1, 2), c(0, 0), diag(2), diag(2))
interval <- full_affine_interval(pair, 1, c(1, 1), 1e-17, c(1, 1), 1)
stopifnot(interval$perspective == 1, all(interval$area_weights == 0))
affine_close(interval$center, 1)
affine_close(interval$sd / 1e-17, 1)
affine_close(interval$worst_cross_cov / (1e-34 / 2), c(1, 1))
cat("PASS full-affine very precise benchmark-only endpoints and covariance certificates\n")

epsilon <- .Machine$double.eps
interval <- full_affine_interval(pair, 1, c(1, 1), 1e-18, c(1, 1 + epsilon), 0)
expected_variance <- epsilon^2 / 4 + 1e-36 * (1 + epsilon / 2)^2 / (1 + 1e-36)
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
