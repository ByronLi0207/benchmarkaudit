if (Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE") != "1") library(benchmarkaudit)

local_deviations <- rbind(diag(80), c(1, rep(0, 79)))
weights <- rep(1, nrow(local_deviations))
deviations <- rbind(local_deviations, drop(crossprod(weights, local_deviations)))
scale <- 4 / ncol(deviations)
raw <- replicate_covariance(deviations, scale)
local <- seq_len(nrow(local_deviations))
stopifnot(qr(raw[local, local])$rank == 80,
          inherits(try(fit_local(numeric(81), numeric(81), diag(81), raw[local, local]),
                       silent = TRUE), "try-error"))
shrunk <- replicate_covariance(deviations, scale, shrinkage = .2)
fit <- fit_local(numeric(81), numeric(81), diag(81), shrunk[local, local])
stopifnot(identical(diag(raw), diag(shrunk)), all(is.finite(chol(shrunk))),
          isTRUE(all.equal(shrunk[1, 81], .8 * raw[1, 81])),
          is.finite(robust_interval(fit, 0, weights, sqrt(shrunk[82, 82]), weights, 1)$half_width))
baseline <- matrix(c(-2, 3, 4, 5), 2, dimnames = list(c("Area", "Benchmark"), NULL))
stopifnot(identical(replicate_covariance(baseline, .5), .5 * tcrossprod(baseline)),
          inherits(try(replicate_covariance(rbind(baseline, c(0, 0)), .5, .2), silent = TRUE), "try-error"),
          inherits(try(replicate_covariance(baseline, .5, -1), silent = TRUE), "try-error"))
cat("PASS joint replicate shrinkage preserves marginal variances and repairs the 81-by-80 rank limit.\n")
