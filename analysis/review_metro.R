# Delaware counties and a published metropolitan total that crosses the state boundary.
read_acs_metro <- function() {
  records <- read.csv("inst/extdata/acs_metro_b17001.csv", colClasses = c(geoid = "character"))
  counts <- subset(records, measure == "below_poverty")
  universe <- subset(records, measure == "poverty_universe")
  columns <- sprintf("rep%02d", 1:80)
  metro <- which(counts$level == "metro")
  local <- which(startsWith(counts$geoid, "0500000US10"))
  members <- which(counts$in_metro == 1 & counts$level == "county")
  shared <- intersect(local, members)
  stopifnot(identical(counts$geoid, universe$geoid), length(metro) == 1L,
            length(local) == 3L, length(members) == 11L, length(shared) == 1L,
            counts$geoid[shared] == "0500000US10003")
  for (table in list(counts, universe)) {
    published <- as.matrix(table[, c("estimate", columns)])
    stopifnot(all(published[metro, ] == colSums(published[members, , drop = FALSE])))
  }

  # Counts of the outside counties are used only for the geography check above.
  # Their aggregate latent count enters the analysis with a stated Gaussian prior.
  local_size <- universe$estimate[local] / 1000
  outside_size <- (universe$estimate[metro] - universe$estimate[shared]) / 1000
  prior <- count_prior(c(local_size, outside_size), .12, .02, .04)
  keep <- seq_along(local)
  outside <- length(keep) + 1L
  prior_cov <- prior$cov[keep, keep]
  regression <- drop(solve(prior_cov, prior$cov[keep, outside]))
  residual_var <- prior$cov[outside, outside] - sum(regression * prior$cov[keep, outside])
  intercept <- prior$mean[outside] - sum(regression * prior$mean[keep])
  official_weights <- as.numeric(local %in% shared)
  y <- counts$estimate[local] / 1000
  b <- counts$estimate[metro] / 1000
  rows <- c(local, metro)
  differences <- sweep(as.matrix(counts[rows, columns]), 1L, counts$estimate[rows], "-") / 1000
  full_moe <- 1.645 * sqrt(rowSums(differences^2) * 4 / ncol(differences)) * 1000
  stopifnot(max(abs(full_moe - counts$moe[rows])) < .5, residual_var > 0)

  design <- function(reps) {
    variance <- (4 / length(reps)) * tcrossprod(differences[, reps, drop = FALSE])
    D <- variance[keep, keep]
    c <- variance[keep, outside]
    s <- sqrt(variance[outside, outside])
    s_effective <- sqrt(s^2 + residual_var)
    explained <- sqrt(sum(c * solve(D, c)))
    stopifnot(explained > 0, explained < s)
    list(y = y, z = b - intercept, D = D, c = c, s = s_effective,
         w = official_weights + regression, prior_mean = prior$mean[keep], prior_cov = prior_cov,
         raw_se = s, raw_overlap = explained / s, overlap = explained / s_effective,
         raw_cov = variance)
  }
  matched <- design(seq_len(ncol(differences)))
  joint <- update_benchmark(local_fit(matched), matched$z, matched$w, matched$s, matched$c)
  H <- rbind(cbind(diag(length(keep)), 0), c(official_weights, 1))
  prior_to_obs <- prior$cov %*% t(H)
  coefficient <- t(solve(H %*% prior_to_obs + matched$raw_cov, t(prior_to_obs)))
  mean <- prior$mean + drop(coefficient %*% (c(y, b) - H %*% prior$mean))
  covariance <- prior$cov - coefficient %*% t(prior_to_obs)
  max_mean_gap <- max(abs(mean[keep] - joint$mean))
  max_cov_gap <- max(abs(covariance[keep, keep] - joint$cov))
  stopifnot(!joint$duplicate, max_mean_gap < 1e-8, max_cov_gap < 1e-8)
  list(design = matched, odd = design(seq(1L, ncol(differences), 2L)),
       even = design(seq(2L, ncol(differences), 2L)), joint = joint,
       replicate_count = ncol(differences), shares = official_weights,
       mean_gap = max_mean_gap, cov_gap = max_cov_gap)
}

metro_coverage <- function(working, truth, targets, repetitions, seed, evaluation, training_reps) {
  set.seed(seed)
  draws <- simulate_draws(truth, repetitions)
  true_direction <- drop(forwardsolve(design_factor(truth$D), truth$c)) / (truth$s * truth$overlap)
  do.call(rbind, lapply(names(targets), function(id) {
    target <- targets[[id]]
    # The odd/even split checks sensitivity to working inputs. It does not create
    # independent survey samples. Gaussian draws use the evaluation covariance.
    fitted <- local_fit(working)
    caps <- c(measured = working$overlap,
              outside_prior_bound = working$raw_se / working$s,
              physical_maximum = 1)
    specs <- lapply(caps, function(cap) {
      interval <- robust_interval(fitted, working$z, working$w, working$s, target, cap)
      list(a = drop(crossprod(fitted$gain, target - interval$benchmark_weight * working$w)),
           b = interval$benchmark_weight, half_width = interval$half_width)
    })
    hits <- simulation_indicators(truth, target, specs, draws, true_direction, truth$overlap)
    do.call(rbind, lapply(names(specs), function(rule) {
      spec <- specs[[rule]]
      p <- mean(hits[, rule])
      mcse <- sqrt(p * (1 - p) / repetitions)
      analytic <- normal_coverage(spec$half_width, affine_error(truth, target, spec, truth$c)$var)
      stopifnot(abs(analytic - p) <= 5 * mcse + .0005)
      data.frame(evaluation = evaluation, target = id, rule = rule,
                 calibration_replicates = training_reps, evaluation_replicates = training_reps,
                 design_overlap_calibration = working$raw_overlap, design_overlap_evaluation = truth$raw_overlap,
                 radius = caps[[rule]], effective_overlap_calibration = working$overlap,
                 effective_overlap_evaluation = truth$overlap,
                 width_people = 2 * spec$half_width * 1000,
                 analytic_coverage = analytic, simulated_coverage = p, mcse = mcse,
                 draws = repetitions, seed = seed)
    }))
  }))
}

run_review_metro <- function(repetitions, seed) {
  study <- read_acs_metro()
  data <- study$design
  regional <- local_fit(data)
  targets <- list(delaware_total = rep(1, length(data$y)), new_castle_county = study$shares)
  precision <- do.call(rbind, lapply(names(targets), function(id) {
    t <- targets[[id]]
    local_var <- sum(t * (regional$cov %*% t))
    joint_var <- sum(t * (study$joint$cov %*% t))
    gain <- (local_var - joint_var) / local_var
    result <- benchmark_audit(regional, data$w, data$s, t, data$overlap)
    stopifnot(gain > 0, gain >= result$guaranteed_gain - 1e-10)
    data.frame(target = id, total_counties = length(data$y), shared_counties = sum(study$shares),
               replicate_count = study$replicate_count, design_overlap = data$raw_overlap,
               effective_overlap = data$overlap, benchmark_design_se_people = 1000 * data$raw_se,
               benchmark_effective_se_people = 1000 * data$s,
               known_covariance_gain = gain, gain_floor_at_measured_overlap = result$guaranteed_gain,
               reference_mean_gap_people = 1000 * study$mean_gap,
               reference_covariance_gap_people_squared = 1e6 * study$cov_gap)
  }))
  coverage <- rbind(
    metro_coverage(data, data, targets, repetitions, seed, "full_release", study$replicate_count),
    metro_coverage(study$odd, study$even, targets, repetitions, seed + 1L, "odd_to_even", 40L),
    metro_coverage(study$even, study$odd, targets, repetitions, seed + 2L, "even_to_odd", 40L)
  )
  stopifnot(all(subset(coverage, evaluation == "full_release")$analytic_coverage >= nominal - 1e-10))
  roundtrip_csv(precision, "review_acs_metro.csv")
  roundtrip_csv(coverage, "review_acs_metro_calibration.csv")
  cat("PASS nonnested ACS benchmark against full conditioning and Gaussian coverage checks.\n")
  total <- subset(precision, target == "delaware_total")
  split_total <- subset(coverage, target == "delaware_total" & evaluation != "full_release" & rule == "measured")
  list(designOverlap = total$design_overlap, effectiveOverlap = total$effective_overlap,
       gain = total$known_covariance_gain, minimumSplitCoverage = min(split_total$analytic_coverage))
}
