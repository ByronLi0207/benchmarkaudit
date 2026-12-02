# Validation cases evaluated with the same estimator used by the public API.

summarize_acs <- function(designs) {
  design_rows <- list()
  covariance_rows <- list()
  interval_rows <- list()
  design_sensitivity <- list()
  for (data in designs) {
    local <- local_fit(data)
    overlap <- min(1, data$design_overlap)
    actual <- update_benchmark(local, data$z, data$w, data$s, data$c)
    design_rows[[data$id]] <- data.frame(
      case = data$id, units = if (data$unit_multiplier == 1000) "people" else data$unit,
      replicate_count = data$reps,
      overlap = data$design_overlap, explained_share = data$design_overlap^2,
      overlap_if_only_D_diagonalized = data$diagonal_overlap,
      diagonalized_block_feasible = data$diagonal_overlap <= 1 + 1e-12,
      max_count_moe_gap_people = data$max_moe_gap,
      max_absolute_area_correlation = data$max_area_correlation,
      point_aggregation_gap = data$additive_gap * data$unit_multiplier,
      max_replicate_aggregation_gap = data$max_replicate_gap * data$unit_multiplier,
      max_rate_reconstruction_gap_with_replicate_denominators_pp =
        data$maximum_rate_reconstruction_gap,
      joint_min_eigenvalue = data$joint_min_eigenvalue * data$unit_multiplier^2,
      exact_duplicate = actual$duplicate)
    error <- rbind(cbind(data$D, data$c), c(data$c, data$s^2)) * data$unit_multiplier^2
    labels <- c(data$labels, "State benchmark")
    dimnames(error) <- list(row_area = labels, column_area = labels)
    covariance_rows[[data$id]] <- cbind(case = data$id, as.data.frame(as.table(error), responseName = "covariance"))
    for (target_id in names(data$targets)) {
      target <- data$targets[[target_id]]$vector
      variance <- sum(target * (local$cov %*% target))
      reference <- posterior_interval(data, local, target, data$c, data$z)
      independent <- posterior_interval(data, local, target, numeric(length(target)), data$z)
      full <- benchmark_audit(local, data$w, data$s, target, overlap)
      robust <- robust_interval(local, data$z, data$w, data$s, target, overlap, nominal)
      stopifnot(reference$reference_error < 1e-6)
      interval_rows[[paste(data$id, target_id)]] <- data.frame(
        case = data$id, target = target_id, target_label = data$targets[[target_id]]$label,
        method = methods_order,
        center = data$unit_multiplier * c(sum(target * data$y), sum(target * local$mean),
                                           sum(target * independent$mean), sum(target * actual$mean),
                                           robust$center),
        interval_width = 2 * critical * data$unit_multiplier *
          c(sqrt(sum(target * (data$D %*% target))), sqrt(variance),
            sqrt(max(0, independent$variance)), sqrt(max(0, reference$variance)), robust$sd),
        zero_gain_radius = full$zero_gain_radius, guaranteed_gain = full$guaranteed_gain,
        robust_benchmark_weight = robust$benchmark_weight,
        exact_duplicate = actual$duplicate, block_reference_error = reference$reference_error)
      for (covariance_model in c("replicate", "diagonal")) {
        working <- data
        implied <- data$design_overlap
        if (covariance_model == "diagonal") {
          working$D <- diag(diag(working$D))
          implied <- data$diagonal_overlap
        }
        feasible <- implied <= 1 + 1e-12
        residual_variance <- data$s^2 - 2 * sum(data$w * data$c) +
          sum(data$w * (working$D %*% data$w))
        residual_se <- if (feasible) sqrt(max(0, residual_variance)) * data$unit_multiplier else NA_real_
        if (covariance_model == "replicate" && actual$duplicate) residual_se <- 0
        fit <- local_fit(working)
        for (budget_source in c("common", "implied")) {
          budget <- if (budget_source == "common") .95 else min(1, implied)
          comparison <- benchmark_audit(fit, data$w, data$s, target, budget)
          design_sensitivity[[length(design_sensitivity) + 1L]] <- data.frame(
            case = data$id, target = target_id, covariance_model = covariance_model,
            budget_source = budget_source, radius = budget, implied_overlap = implied,
            cross_covariance_feasible = feasible,
            contains_reference_overlap = feasible && budget + 1e-12 >= implied,
            aggregation_residual_se = residual_se,
            cancellation_radius = comparison$zero_gain_radius,
            independent_gain = comparison$independent_gain,
            guaranteed_gain = comparison$guaranteed_gain
          )
        }
      }
    }
  }
  list(design = do.call(rbind, design_rows), covariance = do.call(rbind, covariance_rows),
       intervals = do.call(rbind, interval_rows), sensitivity = do.call(rbind, design_sensitivity))
}

sensitivity_study <- function(data) {
  out <- list()
  for (corr in c(-.03, 0, .20)) {
    for (scale in c(.5, 1, 2)) {
      modified <- data
      area_se <- sqrt(diag(data$D))
      modified$D <- (1 - corr) * data$D + corr * tcrossprod(area_se)
      modified$prior_cov <- data$prior_cov * scale^2
      local <- local_fit(modified)
      for (target_id in names(data$targets)) {
        target <- data$targets[[target_id]]$vector
        for (r in c(.20, .70, .95)) {
          audit <- benchmark_audit(local, data$w, data$s, target, r)
          robust <- robust_interval(local, data$z, data$w, data$s, target, r)
          saving <- 1 - robust$sd / sqrt(audit$local_variance)
          out[[length(out) + 1L]] <- data.frame(
            target = target_id, target_label = data$targets[[target_id]]$label,
            area_error_correlation = corr, prior_sd_multiplier = scale, radius = r,
            explained_share_bound = r^2, independent_gain = audit$independent_gain,
            guaranteed_gain = audit$guaranteed_gain, zero_gain_radius = audit$zero_gain_radius,
            robust_width_saving = saving, robust_weight = robust$benchmark_weight,
            include_at_five_percent_width_saving = saving >= .05
          )
        }
      }
    }
  }
  do.call(rbind, out)
}

fixed_truth_stress <- function(data, draws, target_id, radius, direction, result) {
  target <- data$targets[[target_id]]$vector
  j <- which.max(data$size)
  # These shifts are prespecified perturbations of the latent rates from the prior mean.
  truth <- list(prior_center = data$prior_mean,
                common_plus_6pp = data$prior_mean + .06 * data$size,
                selected_area_plus_15pp = data$prior_mean + .15 * data$size *
                  as.integer(seq_along(data$y) == j))
  cross <- covariance_at(data, direction, radius)
  do.call(rbind, lapply(names(truth), function(id) {
    fixed <- truth[[id]]
    hits <- simulation_indicators(data, target, result$specs, draws, direction, radius, fixed)
    do.call(rbind, lapply(methods_order, function(method) {
      spec <- result$specs[[method]]
      error <- affine_error(data, target, spec, cross, fixed)
      p <- mean(hits[, method])
      data.frame(target = target_id, truth = id, radius = radius, method = method,
                 bias = error$bias * data$unit_multiplier,
                 analytic_coverage = normal_coverage(spec$half_width, error$var, error$bias),
                 simulated_coverage = p, coverage_mcse = sqrt(p * (1 - p) / draws$n),
                 repetitions = draws$n, interval_width = 2 * data$unit_multiplier * spec$half_width)
    }))
  }))
}

sample_budget <- function(data, local, target, radius, n = 256L) {
  robust <- robust_interval(local, data$z, data$w, data$s, target, radius, nominal)
  spec <- interval_spec(drop(crossprod(local$gain, target - robust$benchmark_weight * data$w)),
                        robust$benchmark_weight, robust$sd^2)
  dots <- replicate(n, {
    direction <- unit_vector(rnorm(length(target)))
    cross <- covariance_at(data, direction, radius * runif(1))
    normal_coverage(spec$half_width, affine_error(data, target, spec, cross)$var)
  })
  attained <- normal_coverage(spec$half_width,
                               affine_error(data, target, spec, robust$worst_cross_cov)$var)
  c(sample_min = min(dots), constructed_worst = attained)
}
