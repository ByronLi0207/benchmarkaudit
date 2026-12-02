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
    do.call(rbind, lapply(names(calibration[[1L]][[id]]), function(method) {
      development <- lapply(calibration, function(fit) fit[[id]][[method]])
      tests <- lapply(evaluation, function(fit) fit[[id]][[method]])
      cal <- rule_columns(development)
      test <- rule_columns(tests)
      scale <- uniroot(function(multiplier) mean(refit_probability(cal, multiplier)) - nominal,
                       c(0, 10), tol = 1e-12)$root
      stopifnot(abs(mean(refit_probability(cal, scale)) - nominal) < 1e-10)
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
        data.frame(target = id, method = method, width_calibration = calibration_name,
                   width_multiplier = multiplier, mean_width_people = 2000 * mean(test[, 1L]) * multiplier,
                   analytic_coverage = mean(analytic), analytic_mcse = stats::sd(analytic) / sqrt(independent_fits),
                   simulated_coverage = mean(simulated), simulated_cluster_mcse = mcse,
                   holdouts_per_fit = holdout_n)
      }
      rbind(summarize(1, "as_fitted"), summarize(scale, "target_nominal"))
    }))
  }))
}

run_review_refits <- function(cchs, metro, seed, default_radius) {
  cchs_target <- cchs$targets$total$vector
  direction <- prepare_target(cchs, local_fit(cchs), cchs_target)$directions$cancellation
  cross <- covariance_at(cchs, direction, default_radius)
  laws <- list(cchs_synthetic = list(
    prior = list(mean = cchs$prior_mean, cov = cchs$prior_cov), weights = cchs$w,
    joint_cov = rbind(cbind(cchs$D, cross), c(cross, cchs$s^2)), raw_overlap = default_radius,
    targets = list(provincial_total = cchs_target)),
    acs_metro = list(prior = metro$prior, weights = c(metro$shares, 1),
                     joint_cov = metro$design$raw_cov, raw_overlap = metro$design$raw_overlap,
                     targets = list(delaware_total = rep(1, length(metro$shares)), new_castle_county = metro$shares)))
  calibration_count <- 400L
  evaluation_count <- 800L
  training_n <- 80L
  results <- lapply(seq_along(laws), function(i) {
    law <- laws[[i]]
    fit_seed <- seed + (i - 1L) * 3L
    set.seed(fit_seed)
    calibration <- refit_pilots(law, calibration_count, training_n)
    radius <- function(pilots) vapply(pilots, function(fit) fit$working$raw_overlap, numeric(1))
    buffer <- max(0, as.numeric(stats::quantile(law$raw_overlap - radius(calibration), .95, type = 8)))
    set.seed(fit_seed + 1L)
    evaluation <- refit_pilots(law, evaluation_count, training_n)
    observed_r <- radius(evaluation)
    caps <- pmin(1, observed_r + buffer)
    measured_inclusion <- mean(observed_r >= law$raw_overlap)
    calibrated_inclusion <- mean(caps >= law$raw_overlap)
    calibration_rules <- lapply(calibration, refit_rules, law = law, buffer = buffer)
    evaluation_rules <- lapply(evaluation, refit_rules, law = law, buffer = buffer)
    set.seed(fit_seed + 2L)
    coverage <- evaluate_refits(law, calibration_rules, evaluation_rules, 128L)
    list(coverage = cbind(scenario = names(laws)[i], coverage),
         radius = data.frame(scenario = names(laws)[i], reference_raw_overlap = law$raw_overlap,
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
  })
  roundtrip_csv(do.call(rbind, lapply(results, `[[`, "coverage")), "review_refit_coverage.csv")
  roundtrip_csv(do.call(rbind, lapply(results, `[[`, "radius")), "review_refit_budgets.csv")
  cat("PASS independent parametric refits and held-out Gaussian coverage checks.\n")
}
