# Delaware counties and a published metropolitan total that crosses the state boundary.
reduce_metro <- function(prior, joint_cov, weights, y, benchmark) {
  keep <- seq_along(weights)
  outside <- length(keep) + 1L
  T <- prior$cov[keep, keep]
  regression <- drop(solve(T, prior$cov[keep, outside]))
  residual_var <- prior$cov[outside, outside] - sum(regression * prior$cov[keep, outside])
  intercept <- prior$mean[outside] - sum(regression * prior$mean[keep])
  D <- joint_cov[keep, keep]
  c <- joint_cov[keep, outside]
  s <- sqrt(joint_cov[outside, outside])
  s_effective <- sqrt(s^2 + residual_var)
  explained <- sqrt(sum(c * solve(D, c)))
  stopifnot(residual_var > 0, explained < s)
  list(y = y, z = benchmark - intercept, D = D, c = c, s = s_effective,
       w = weights + regression, prior_mean = prior$mean[keep], prior_cov = T,
       raw_se = s, raw_overlap = explained / s, overlap = explained / s_effective,
       raw_cov = joint_cov)
}

read_acs_metro <- function(outside_prior = c("aggregate", "counties"),
                           path = "inst/extdata/acs_metro_b17001.csv") {
  outside_prior <- match.arg(outside_prior)
  records <- read.csv(path, colClasses = c(geoid = "character"))
  counts <- subset(records, measure == "below_poverty")
  universe <- subset(records, measure == "poverty_universe")
  columns <- sprintf("rep%02d", 1:80)
  metro <- which(counts$level == "metro")
  local <- which(grepl("^050(00|0000)US10[0-9]{3}$", counts$geoid))
  members <- which(counts$in_metro == 1 & counts$level == "county")
  shared <- intersect(local, members)
  fips <- sub("^.*US", "", counts$geoid)
  stopifnot(identical(counts$geoid, universe$geoid), length(metro) == 1L, fips[metro] == "37980",
            length(local) == 3L, length(members) == 11L, length(shared) == 1L,
            fips[shared] == "10003")
  for (table in list(counts, universe)) {
    published <- as.matrix(table[, c("estimate", columns)])
    stopifnot(all(published[metro, ] == colSums(published[members, , drop = FALSE])))
  }

  local_size <- universe$estimate[local] / 1000
  outside_counties <- setdiff(members, shared)
  outside_sizes <- universe$estimate[outside_counties] / 1000
  outside_size <- sum(outside_sizes)
  prior <- count_prior(c(local_size, outside_size), .12, .02, .04)
  keep <- seq_along(local)
  outside <- length(keep) + 1L
  if (outside_prior == "counties") {
    # Shared rate variation still applies to the total. County-specific
    # variation is independent, so its variances add before marginalization.
    prior$cov[outside, outside] <- (.02 * outside_size)^2 + sum((.04 * outside_sizes)^2)
  }
  official_weights <- as.numeric(local %in% shared)
  y <- counts$estimate[local] / 1000
  b <- counts$estimate[metro] / 1000
  rows <- c(local, metro)
  differences <- sweep(as.matrix(counts[rows, columns]), 1L, counts$estimate[rows], "-") / 1000
  full_moe <- 1.645 * sqrt(rowSums(differences^2) * 4 / ncol(differences)) * 1000
  stopifnot(max(abs(full_moe - counts$moe[rows])) < .5)

  design <- function(reps) {
    covariance <- (4 / length(reps)) * tcrossprod(differences[, reps, drop = FALSE])
    reduce_metro(prior, covariance, official_weights, y, b)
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
  components <- NULL
  if (outside_prior == "counties") {
    # Use the separately released county counts as an alternative to the metro total.
    component_rows <- c(local, outside_counties)
    values <- counts$estimate[component_rows] / 1000
    shifts <- sweep(as.matrix(counts[component_rows, columns]), 1L, counts$estimate[component_rows], "-") / 1000
    design_cov <- (4 / ncol(shifts)) * tcrossprod(shifts)
    component_prior <- count_prior(c(local_size, outside_sizes), .12, .02, .04)
    collapse_prior <- rbind(cbind(diag(length(keep)), matrix(0, length(keep), length(outside_sizes))),
                           c(rep(0, length(keep)), rep(1, length(outside_sizes))))
    collapse_design <- collapse_prior
    collapse_design[outside, keep] <- official_weights
    stopifnot(max(abs(collapse_design %*% design_cov %*% t(collapse_design) - matched$raw_cov)) < 1e-8,
              max(abs(collapse_prior %*% component_prior$cov %*% t(collapse_prior) - prior$cov)) < 1e-8,
              max(abs(drop(collapse_design %*% values) - c(y, b))) < 1e-10)
    fit <- fit_local(values, component_prior$mean, component_prior$cov, design_cov)
    reference <- solve(solve(component_prior$cov) + solve(design_cov))
    stopifnot(max(abs(fit$cov - reference)) < 1e-8)
    components <- list(cov = fit$cov[keep, keep], outside_n = length(outside_counties))
  }
  list(design = matched, odd = design(seq(1L, ncol(differences), 2L)),
       even = design(seq(2L, ncol(differences), 2L)), joint = joint,
       first_half = design(1:40), last_half = design(41:80), components = components,
       replicate_count = ncol(differences), shares = official_weights, county_fips = fips[local],
       component_fips = fips[members], prior = prior,
       mean_gap = max_mean_gap, cov_gap = max_cov_gap)
}

metro_coverage <- function(working, truth, targets, repetitions, seed, evaluation, training_reps) {
  set.seed(seed)
  draws <- simulate_draws(truth, repetitions)
  true_direction <- drop(forwardsolve(design_factor(truth$D), truth$c)) / (truth$s * truth$overlap)
  do.call(rbind, lapply(names(targets), function(id) {
    target <- targets[[id]]
    # Both column splits are covariance sensitivity checks within one release.
    # Gaussian draws use the evaluation covariance.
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

metro_precision <- function(study, targets) {
  data <- study$design
  regional <- local_fit(data)
  do.call(rbind, lapply(names(targets), function(id) {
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
}

run_review_metro <- function(study, repetitions, seed) {
  data <- study$design
  targets <- list(delaware_total = rep(1, length(data$y)), new_castle_county = study$shares)
  precision <- metro_precision(study, targets)
  county_study <- read_acs_metro("counties")
  county_prior <- metro_precision(county_study, targets)
  stopifnot(all(county_prior$design_overlap == precision$design_overlap),
            all(county_prior$effective_overlap > precision$effective_overlap))
  roundtrip_csv(rbind(cbind(outside_prior = "aggregate", precision),
                     cbind(outside_prior = "counties", county_prior)), "review_acs_metro_prior.csv")
  local <- local_fit(county_study$design)
  components <- do.call(rbind, lapply(names(targets), function(id) {
    t <- targets[[id]]
    local_var <- sum(t * (local$cov %*% t))
    variances <- c(local_var, sum(t * (county_study$joint$cov %*% t)),
                   sum(t * (county_study$components$cov %*% t)))
    stopifnot(all(diff(variances) <= 1e-9))
    data.frame(target = id, inputs = c("delaware_counties", "add_metro_total", "add_outside_counties"),
               outside_counties = county_study$components$outside_n,
               known_covariance_gain = 1 - variances / local_var,
               interval_width_people = 2000 * critical * sqrt(variances))
  }))
  roundtrip_csv(components, "review_acs_metro_components.csv")
  coverage <- rbind(
    metro_coverage(data, data, targets, repetitions, seed, "full_release", study$replicate_count),
    metro_coverage(study$odd, study$even, targets, repetitions, seed + 1L, "odd_to_even", 40L),
    metro_coverage(study$even, study$odd, targets, repetitions, seed + 2L, "even_to_odd", 40L),
    metro_coverage(study$first_half, study$last_half, targets, repetitions, seed + 20L, "first_to_last", 40L),
    metro_coverage(study$last_half, study$first_half, targets, repetitions, seed + 21L, "last_to_first", 40L)
  )
  stopifnot(all(subset(coverage, evaluation == "full_release")$analytic_coverage >= nominal - 1e-10))
  roundtrip_csv(precision, "review_acs_metro.csv")
  roundtrip_csv(coverage, "review_acs_metro_calibration.csv")
  cat("PASS nonnested ACS benchmark against full conditioning and Gaussian coverage checks.\n")
  total <- subset(precision, target == "delaware_total")
  split_total <- subset(coverage, target == "delaware_total" & rule == "measured")
  alternating <- subset(split_total, evaluation %in% c("odd_to_even", "even_to_odd"))$analytic_coverage
  blocked <- subset(split_total, evaluation %in% c("first_to_last", "last_to_first"))$analytic_coverage
  list(designOverlap = total$design_overlap, effectiveOverlap = total$effective_overlap,
       gain = total$known_covariance_gain,
       countyPriorGain = subset(county_prior, target == "delaware_total")$known_covariance_gain,
       componentPriorGain = subset(components, target == "delaware_total" &
         inputs == "add_outside_counties")$known_covariance_gain,
       minimumSplitCoverage = min(alternating), minimumBlockedCoverage = min(blocked),
       maximumBlockedCoverage = max(blocked))
}
