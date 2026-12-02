# Parametric refitting with separate calibration and evaluation cohorts.
refit_pilots <- function(law, count, training_n) {
  L <- t(chol(unname(law$joint_cov)))
  P <- t(chol(law$prior$cov))
  n <- nrow(L) - 1L
  lapply(seq_len(count), function(i) {
    errors <- L %*% matrix(rnorm(nrow(L) * training_n), nrow(L))
    design <- tcrossprod(errors) / training_n
    populations <- law$prior$mean + P %*% matrix(rnorm(nrow(P) * training_n), nrow(P))
    prior <- list(mean = rowMeans(populations), cov = stats::cov(t(populations)))
    working <- if (length(law$weights) > n) {
      reduce_metro(prior, design, law$weights[seq_len(n)], numeric(n), 0)
    } else {
      D <- design[seq_len(n), seq_len(n)]
      cross <- design[seq_len(n), n + 1L]
      s <- sqrt(design[n + 1L, n + 1L])
      list(y = numeric(n), z = 0, D = D, s = s, raw_se = s, w = law$weights,
           raw_overlap = sqrt(sum(cross * solve(D, cross))) / s,
           prior_mean = prior$mean, prior_cov = prior$cov)
    }
    list(working = working, full_prior = prior)
  })
}

refit_rules <- function(pilot, law, buffer) {
  working <- pilot$working
  fit <- local_fit(working)
  n <- length(working$y)
  local_index <- seq_len(n)
  raw_cap <- min(1, working$raw_overlap + buffer)
  prior_residual_scale <- working$raw_se / working$s
  measured <- working$raw_overlap * prior_residual_scale
  calibrated <- raw_cap * prior_residual_scale
  lapply(law$targets, function(target) {
    regional_a <- drop(crossprod(fit$gain, target))
    restricted <- function(radius) {
      interval <- robust_interval(fit, working$z, working$w, working$s, target, radius)
      interval$a <- drop(crossprod(fit$gain, target - interval$benchmark_weight * working$w))
      interval
    }
    affine <- full_affine_interval(fit, working$z, working$w, working$s, target, calibrated)
    affine$a <- affine$area_weights
    specs <- list(regional_only = list(a = regional_a, benchmark_weight = 0,
                                     half_width = critical * sqrt(sum(target * (fit$cov %*% target)))),
                  restricted_measured = restricted(measured),
                  restricted_calibrated = restricted(calibrated),
                  full_affine_calibrated = affine)
    lapply(specs, function(spec) {
      sampling <- c(spec$a, spec$benchmark_weight)
      latent <- spec$benchmark_weight * law$weights
      latent[local_index] <- latent[local_index] + spec$a - target
      bias <- sum(latent * (law$prior$mean - pilot$full_prior$mean))
      var <- sum(latent * (law$prior$cov %*% latent)) +
        sum(sampling * (law$joint_cov %*% sampling))
      stopifnot(var > 0, spec$half_width > 0)
      list(width = spec$half_width, bias = bias, var = var, latent = latent, sampling = sampling)
    })
  })
}

rule_columns <- function(fits) {
  fields <- c("width", "bias", "var")
  t(vapply(fits, function(rule) unlist(rule[fields], use.names = FALSE), numeric(length(fields))))
}

refit_probability <- function(columns, scale) {
  limits <- columns[, 1L] * scale
  sd <- sqrt(columns[, 3L])
  pnorm((limits - columns[, 2L]) / sd) - pnorm((-limits - columns[, 2L]) / sd)
}

evaluate_refits <- function(law, calibration, evaluation, holdout_n) {
  prior_root <- t(chol(law$prior$cov))
  design_root <- t(chol(law$joint_cov))
  holdout <- lapply(evaluation, function(fit) {
    list(populations = prior_root %*% matrix(rnorm(nrow(prior_root) * holdout_n), nrow(prior_root)),
         errors = design_root %*% matrix(rnorm(nrow(design_root) * holdout_n), nrow(design_root)))
  })
  do.call(rbind, lapply(names(law$targets), function(id) {
    methods <- names(calibration[[1L]][[id]])
    multipliers <- setNames(vapply(methods, function(method) {
      cal <- rule_columns(lapply(calibration, function(fit) fit[[id]][[method]]))
      scale <- uniroot(function(multiplier) mean(refit_probability(cal, multiplier)) - nominal,
                       c(0, 10), tol = 1e-12)$root
      stopifnot(abs(mean(refit_probability(cal, scale)) - nominal) < 1e-10)
      scale
    }, numeric(1)), methods)
    reference <- "restricted_calibrated"
    reference_widths <- vapply(evaluation, function(fit) fit[[id]][[reference]]$width, numeric(1))
    do.call(rbind, lapply(methods, function(method) {
      tests <- lapply(evaluation, function(fit) fit[[id]][[method]])
      test <- rule_columns(tests)
      summarize <- function(multiplier, calibration_name) {
        analytic <- refit_probability(test, multiplier)
        simulated <- vapply(seq_along(tests), function(i) {
          rule <- tests[[i]]
          values <- holdout[[i]]
          error <- rule$bias + drop(crossprod(rule$latent, values$populations)) +
            drop(crossprod(rule$sampling, values$errors))
          mean(abs(error) <= multiplier * rule$width)
        }, numeric(1))
        independent_fits <- length(tests)
        mcse <- stats::sd(simulated) / sqrt(independent_fits)
        check_se <- stats::sd(simulated - analytic) / sqrt(independent_fits)
        stopifnot(abs(mean(simulated - analytic)) <= 5 * check_se + .0005)
        paired_widths <- (multiplier * test[, 1L] -
          (if (calibration_name == "as_fitted") 1 else multipliers[[reference]]) * reference_widths) * 2000
        data.frame(target = id, method = method, width_calibration = calibration_name,
                   width_multiplier = multiplier, mean_width_people = 2000 * mean(test[, 1L]) * multiplier,
                   paired_width_difference_vs_restricted_people = mean(paired_widths),
                   paired_width_difference_mcse_people = stats::sd(paired_widths) / sqrt(independent_fits),
                   analytic_coverage = mean(analytic), analytic_mcse = stats::sd(analytic) / sqrt(independent_fits),
                   simulated_coverage = mean(simulated), simulated_cluster_mcse = mcse,
                   holdouts_per_fit = holdout_n)
      }
      rbind(summarize(1, "as_fitted"), summarize(multipliers[[method]], "target_nominal"))
    }))
  }))
}

pilot_radii <- function(pilots) vapply(pilots, function(fit) fit$working$raw_overlap, numeric(1))

refit_buffer <- function(law, calibration) {
  max(0, as.numeric(stats::quantile(law$raw_overlap - pilot_radii(calibration), .95, type = 8)))
}

run_review_refits <- function(cchs, metro, earlier_metro, seed, default_radius) {
  cchs_target <- cchs$targets$total$vector
  direction <- prepare_target(cchs, local_fit(cchs), cchs_target)$directions$cancellation
  cchs_law <- function(data) {
    cross <- covariance_at(data, direction, default_radius)
    list(prior = list(mean = data$prior_mean, cov = data$prior_cov), weights = data$w,
         joint_cov = rbind(cbind(data$D, cross), c(cross, data$s^2)), raw_overlap = default_radius,
         targets = list(provincial_total = cchs_target))
  }
  metro_law <- function(study) {
    list(prior = study$prior, weights = c(study$shares, 1),
         joint_cov = study$design$raw_cov, raw_overlap = study$design$raw_overlap,
         targets = list(delaware_total = rep(1, length(study$shares)), new_castle_county = study$shares))
  }
  bc <- cchs_law(cchs)
  acs <- metro_law(metro)
  scenarios <- list(cchs_synthetic = list(calibration = bc, evaluation = bc),
                    acs_metro = list(calibration = acs, evaluation = acs),
                    acs_earlier_to_later = list(calibration = metro_law(earlier_metro), evaluation = acs))
  calibration_count <- 400L
  evaluation_count <- 800L
  training_n <- 80L
  results <- lapply(seq_along(scenarios), function(i) {
    case <- names(scenarios)[i]
    calibration_law <- scenarios[[i]]$calibration
    evaluation_law <- scenarios[[i]]$evaluation
    fit_seed <- seed + (i - 1L) * 3L
    set.seed(fit_seed)
    calibration <- refit_pilots(calibration_law, calibration_count, training_n)
    buffer <- refit_buffer(calibration_law, calibration)
    set.seed(fit_seed + 1L)
    evaluation <- refit_pilots(evaluation_law, evaluation_count, training_n)
    observed_r <- pilot_radii(evaluation)
    caps <- pmin(1, observed_r + buffer)
    measured_inclusion <- mean(observed_r >= evaluation_law$raw_overlap)
    calibrated_inclusion <- mean(caps >= evaluation_law$raw_overlap)
    calibration_rules <- lapply(calibration, refit_rules, law = calibration_law, buffer = buffer)
    evaluation_rules <- lapply(evaluation, refit_rules, law = evaluation_law, buffer = buffer)
    set.seed(fit_seed + 2L)
    coverage <- evaluate_refits(evaluation_law, calibration_rules, evaluation_rules, 128L)
    result <- list(coverage = cbind(scenario = case, coverage),
         radius = data.frame(scenario = case, reference_raw_overlap = evaluation_law$raw_overlap,
                             calibration_raw_overlap = calibration_law$raw_overlap,
                             mean_measured_radius = mean(observed_r), calibrated_buffer = buffer,
                             mean_buffered_radius = mean(caps),
                             raw_overlap_under_measured_budget = measured_inclusion,
                             measured_inclusion_mcse = sqrt(measured_inclusion * (1 - measured_inclusion) / evaluation_count),
                             raw_overlap_under_calibrated_budget = calibrated_inclusion,
                             calibrated_inclusion_mcse = sqrt(calibrated_inclusion * (1 - calibrated_inclusion) / evaluation_count),
                             covariance_training_n = training_n, prior_training_n = training_n,
                             calibration_fits = calibration_count, evaluation_fits = evaluation_count,
                             calibration_seed = fit_seed, evaluation_fit_seed = fit_seed + 1L,
                             evaluation_draw_seed = fit_seed + 2L))
    if (case == "cchs_synthetic") {
      # Keep the fitted models and calibration fixed. Remap the original
      # normalized direction into the changed true sampling covariance.
      stress <- cchs_law(review_design(cchs, .05, 1))
      stressed_rules <- lapply(evaluation, refit_rules, law = stress, buffer = buffer)
      set.seed(fit_seed + 2L)
      result$coverage <- rbind(result$coverage,
        cbind(scenario = "cchs_truth_correlation_005",
              evaluate_refits(stress, calibration_rules, stressed_rules, 128L)))

      calibration_row <- function(table, cohort_seed, cushion) {
        matched <- subset(table, width_calibration == "target_nominal")
        cbind(calibration_seed = cohort_seed, radius_buffer = cushion, matched)
      }
      alternates <- lapply(fit_seed + (30:32), function(calibration_seed) {
        set.seed(calibration_seed)
        other <- refit_pilots(calibration_law, calibration_count, training_n)
        other_buffer <- refit_buffer(calibration_law, other)
        other_calibration <- lapply(other, refit_rules, law = calibration_law, buffer = other_buffer)
        other_evaluation <- lapply(evaluation, refit_rules, law = evaluation_law, buffer = other_buffer)
        set.seed(fit_seed + 2L)
        comparison <- evaluate_refits(evaluation_law, other_calibration, other_evaluation, 128L)
        calibration_row(comparison, calibration_seed, other_buffer)
      })
      roundtrip_csv(do.call(rbind, c(list(calibration_row(coverage, fit_seed, buffer)), alternates)),
                    "review_refit_calibration_repeats.csv")
    }
    result
  })
  roundtrip_csv(do.call(rbind, lapply(results, `[[`, "coverage")), "review_refit_coverage.csv")
  roundtrip_csv(do.call(rbind, lapply(results, `[[`, "radius")), "review_refit_budgets.csv")
  cat("PASS independent parametric refits and held-out Gaussian coverage checks.\n")
}
