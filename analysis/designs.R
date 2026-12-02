# Frozen public margins, design replicates, and stated Gaussian approximations.

source("R/cchs_example.R", local = TRUE)

read_cchs <- function() cchs_example("inst/extdata/cchs_bc.csv")

read_acs <- function() {
  records <- read.csv("inst/extdata/acs_b17001.csv", colClasses = c(geoid = "character"))
  counts <- records[records$measure == "below_poverty", ]
  universe <- records[records$measure == "poverty_universe", ]
  stopifnot(identical(counts$geoid, universe$geoid), counts$level[1] == "state",
            all(counts$level[-1] == "county"))
  rep_cols <- names(counts)[grepl("^rep[0-9]{2}$", names(counts))]
  factor <- 4 / length(rep_cols)
  count_reps <- as.matrix(counts[, rep_cols])
  universe_reps <- as.matrix(universe[, rep_cols])
  count_gaps <- count_reps[1L, ] - colSums(count_reps[-1L, , drop = FALSE])
  universe_gaps <- universe_reps[1L, ] - colSums(universe_reps[-1L, , drop = FALSE])
  stopifnot(all(count_gaps == 0), all(universe_gaps == 0),
            counts$estimate[1] == sum(counts$estimate[-1]),
            universe$estimate[1] == sum(universe$estimate[-1]))
  # With each replicate's own denominators, the state rate is reconstructed
  # from the local totals, including both components of the ratio.
  state_rates <- 100 * count_reps[1L, ] / universe_reps[1L, ]
  recombined <- 100 * colSums(count_reps[-1L, , drop = FALSE]) /
    colSums(universe_reps[-1L, , drop = FALSE])
  maximum_rate_reconstruction_gap <- max(abs(state_rates - recombined))
  stopifnot(maximum_rate_reconstruction_gap == 0)
  cov_of_release <- function(x, reps) factor * tcrossprod(sweep(reps, 1L, x, "-"))
  all_reps <- as.matrix(records[, rep_cols])
  # The publisher uses a rounded 90% multiplier when producing the count MOEs.
  recovered_moe <- 1.645 * sqrt(diag(cov_of_release(records$estimate, all_reps)))
  stopifnot(max(abs(recovered_moe - records$moe)) < .5)
  labels <- sub(", Delaware$", "", counts$area[-1])
  construct <- function(id, unit, unit_multiplier, values, reps, weights, prior) {
    V <- cov_of_release(values, reps)
    D <- V[-1L, -1L, drop = FALSE]
    c <- V[-1L, 1L]
    s <- sqrt(V[1L, 1L])
    list(id = id, label = "ACS Delaware design replicates", unit = unit,
         unit_multiplier = unit_multiplier, y = values[-1L], z = values[1L],
         D = D, c = c, s = s, w = weights, size = universe$estimate[-1L],
         labels = labels, prior_mean = prior$mean, prior_cov = prior$cov,
         targets = make_targets(labels, universe$estimate[-1L], weights),
         reps = ncol(reps), design_overlap = sqrt(sum(c * solve(D, c))) / s,
         diagonal_overlap = sqrt(sum(c^2 / diag(D))) / s,
         additive_gap = values[1L] - sum(weights * values[-1L]),
         max_replicate_gap = max(abs(reps[1L, ] - drop(crossprod(weights, reps[-1L, , drop = FALSE])))),
         max_moe_gap = max(abs(recovered_moe - records$moe)),
         max_area_correlation = max(abs(cov2cor(D)[upper.tri(D)])),
         joint_min_eigenvalue = min(eigen(V, symmetric = TRUE, only.values = TRUE)$values))
  }
  n <- length(labels)
  count_case <- construct("acs_count", "thousand people", 1000, counts$estimate / 1000,
                          count_reps / 1000, rep(1, n),
                          count_prior(universe$estimate[-1] / 1000, .12, .02, .04))
  count_case$additive_gap <- (counts$estimate[1L] - sum(counts$estimate[-1L])) / 1000
  count_case$max_replicate_gap <- max(abs(count_gaps)) / 1000
  # The exact integer additivity checks establish the deterministic relation.
  # Encode it once instead of retaining separately rounded cross-products.
  count_case$c <- drop(count_case$D %*% count_case$w)
  count_case$s <- sqrt(sum(count_case$w * count_case$c))
  count_case$design_overlap <- 1
  count_case$diagonal_overlap <- sqrt(sum(count_case$c^2 / diag(count_case$D))) / count_case$s
  count_case$maximum_rate_reconstruction_gap <- NA_real_
  rate_case <- construct("acs_rate", "percentage points", 1,
                         100 * counts$estimate / universe$estimate,
                         100 * count_reps / universe_reps,
                         universe$estimate[-1] / universe$estimate[1],
                         count_prior(rep(100, n), .12, .02, .04))
  rate_case$maximum_rate_reconstruction_gap <- maximum_rate_reconstruction_gap
  list(counts = count_case, rates = rate_case)
}

design_factor <- function(D) t(chol(D))
encoded_radius <- function(radius) {
  # Preserve the unit-radius scenario to working precision while preventing
  # matrix multiplication from rounding the generated covariance outside the ball.
  if (radius == 1) 1 - 8 * .Machine$double.eps else radius
}

covariance_at <- function(design, direction, radius) {
  design$s * encoded_radius(radius) * drop(design_factor(design$D) %*% direction)
}

local_fit <- function(design) {
  fit_local(design$y, design$prior_mean, design$prior_cov, design$D)
}

unit_vector <- function(vector) {
  length <- sqrt(sum(vector^2))
  if (length == 0) stop("Undefined direction.", call. = FALSE)
  vector / length
}
