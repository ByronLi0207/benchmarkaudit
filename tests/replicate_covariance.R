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

deviations <- matrix(c(1, -2), ncol = 1, dimnames = list(c("Area", "Benchmark"), NULL))
for (power in c(-550, 550)) {
  covariance <- replicate_covariance(deviations * 2^power, 2^(-sign(power) * 1000))
  expected <- matrix(c(1, -2, -2, 4), 2) * 2^(2 * power - sign(power) * 1000)
  stopifnot(identical(unname(covariance), expected),
            identical(rownames(covariance), rownames(deviations)))
}
cat("PASS replicate scaling keeps a representable covariance at both numeric extremes\n")

invalid_deviations <- rbind(c(1, NA_real_), c(1, -2))
message <- tryCatch(replicate_covariance(invalid_deviations, .25), error = conditionMessage)
stopifnot(is.character(message), grepl("row 1, column 2", message, fixed = TRUE),
          grepl("finite numeric", message, fixed = TRUE))
message <- tryCatch(replicate_covariance(matrix(0), .25, .1), error = conditionMessage)
stopifnot(is.character(message), grepl("row 1", message, fixed = TRUE),
          grepl("shrinkage = 0", message, fixed = TRUE))
cat("PASS replicate input errors identify the missing cell and zero-variance row\n")

matched_deviations <- rbind(area = c(r1 = 10, r2 = -10, r3 = 10, r4 = -10),
                            benchmark = c(r1 = 10, r2 = 10, r3 = -10, r4 = -10))
stopifnot(identical(replicate_covariance(matched_deviations, .25),
                    .25 * tcrossprod(matched_deviations)))
message <- tryCatch(replicate_covariance(matched_deviations[, c(1, 2, 1, 4)], .25),
                    error = conditionMessage)
stopifnot(is.character(message), grepl("Replicate ID 'r1'", message, fixed = TRUE),
          grepl("columns 1 and 3", message, fixed = TRUE),
          grepl("Supply each matched replicate column once", message, fixed = TRUE))
cat("PASS duplicate replicate IDs identify the repeated columns\n")
