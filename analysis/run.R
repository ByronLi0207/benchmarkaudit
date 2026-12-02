# Run from the repository root. Frozen inputs make the full validation offline.
for (file in sort(list.files("R", pattern = "[.]R$", full.names = TRUE))) source(file)
for (file in c("designs.R", "simulation.R", "cases.R", "report.R",
               "review_acs.R", "review_comparisons.R", "review_metro.R", "review_refit.R",
               "review_vintage.R", "review_rank.R")) {
  source(file.path("analysis", file))
}

seed <- 20261202L
repetitions <- 50000L
default_radius <- .95
RNGkind("Mersenne-Twister", "Inversion", "Rejection")
set.seed(seed)
cchs <- read_cchs()
acs <- read_acs()
observed <- summarize_acs(acs)
sensitivity <- sensitivity_study(cchs)
fit <- local_fit(cchs)
draws <- simulate_draws(cchs, repetitions)
radii <- seq(0, 1, by = .01)
simulation_radii <- c(0L, 20L, 50L, 70L, 95L, 100L)
scenarios <- list()
simulation_rows <- list()
witness_rows <- list()
direction_rows <- list()
summaries <- list()
conditional_rows <- list()
reference_gap <- 0
witness_gap <- 0
solver_residual <- 0
previous_results <- list()

for (target_id in names(cchs$targets)) {
  target <- cchs$targets[[target_id]]$vector
  setup <- prepare_target(cchs, fit, target)
  summaries[[target_id]] <- list(id = target_id,
                                  label = if (target_id == "total") "Provincial total" else cchs$targets[[target_id]]$label,
                                  cancellationRadius = benchmark_audit(fit, cchs$w, cchs$s, target, 0)$zero_gain_radius)
  for (direction_id in names(setup$directions)) {
    direction_rows[[length(direction_rows) + 1L]] <- data.frame(
      target = target_id, direction = direction_id, area = cchs$labels,
      whitened_direction_component = setup$directions[[direction_id]]
    )
  }
  for (i in seq_along(radii)) {
    radius <- radii[i]
    audit <- benchmark_audit(fit, cchs$w, cchs$s, target, radius)
    robust <- robust_interval(fit, cchs$z, cchs$w, cchs$s, target, radius, nominal)
    solver_residual <- max(solver_residual, abs(audit$solver_residual))
    if (i > 1L) {
      stopifnot(audit$guaranteed_gain <= previous_results$guaranteed_gain + 1e-8,
                robust$sd >= previous_results$worst_sd - 1e-8)
    }
    previous_results <- list(guaranteed_gain = audit$guaranteed_gain, worst_sd = robust$sd)
    if (as.integer(round(100 * radius)) %in% simulation_radii) {
      witness_rows[[length(witness_rows) + 1L]] <- data.frame(
        target = target_id, radius = radius, area = cchs$labels,
        worst_gain_cross_cov_people_squared = audit$worst_cross_cov * cchs$unit_multiplier^2,
        zero_gain_cross_cov_people_squared = audit$zero_gain_witness * cchs$unit_multiplier^2,
        worst_robust_cross_cov_people_squared = robust$worst_cross_cov * cchs$unit_multiplier^2
      )
    }
    for (direction_id in names(setup$directions)) {
      direction <- setup$directions[[direction_id]]
      run_sim <- as.integer(round(100 * radius)) %in% simulation_radii
      result <- eval_scenario(cchs, fit, target, setup, audit, robust, radius, direction,
                              if (run_sim) draws else NULL)
      witness_gap <- max(witness_gap, result$witness_gap)
      reference_gap <- max(reference_gap, result$oracle_reference_error)
      stopifnot(result$intervals$robust$minCoverage >= nominal - 1e-10,
                result$intervals$robust$coverage >= nominal - 1e-10,
                result$oracle_gain >= audit$guaranteed_gain - 1e-8)
      key <- paste(target_id, direction_id, i, sep = "/")
      scenarios[[key]] <- list(target = target_id, direction = direction_id, r = radius,
                               independentGain = audit$independent_gain,
                               guaranteedGain = audit$guaranteed_gain,
                               oracleGain = result$oracle_gain,
                               localVariance = audit$local_variance * cchs$unit_multiplier^2,
                               robustWeight = robust$benchmark_weight,
                               intervals = result$intervals)
      if (run_sim) {
        for (method in methods_order) {
          item <- result$intervals[[method]]
          simulation_rows[[length(simulation_rows) + 1L]] <- data.frame(
            target = target_id, direction = direction_id, radius = radius, method = method,
            interval_width = item$length, analytic_coverage = item$analyticCoverage,
            simulated_coverage = item$simCoverage, coverage_mcse = item$mcse,
            paired_difference_vs_robust = item$pairedDifference,
            paired_mcse_vs_robust = item$pairedMcse,
            repetitions = repetitions, seed = seed
          )
        }
      }
      if (direction_id == "cancellation" && round(100 * radius) == round(100 * default_radius)) {
        conditional_rows[[target_id]] <- fixed_truth_stress(cchs, draws, target_id, radius, direction, result)
      }
    }
  }
}
simulations <- do.call(rbind, simulation_rows)
conditional <- do.call(rbind, conditional_rows)
errors <- abs(simulations$simulated_coverage - simulations$analytic_coverage)
stress_errors <- abs(conditional$simulated_coverage - conditional$analytic_coverage)
check_mc <- function(errors, mcse) {
  all(errors <= 5 * mcse + 0.0005)
}
stopifnot(check_mc(errors, simulations$coverage_mcse),
          check_mc(stress_errors, conditional$coverage_mcse),
          reference_gap < 1e-7, witness_gap < 1e-8, solver_residual < 1e-8)

set.seed(seed + 1L)
budget <- do.call(rbind, lapply(cchs$targets, function(target) {
  sample_budget(cchs, fit, target$vector, default_radius)
}))
stopifnot(min(budget) >= nominal - 1e-10)
checks <- c(
  paste("Reference runtime:", R.version.string),
  sprintf("Mersenne-Twister seed: %d", seed),
  sprintf("Independent draws per selected scenario, reused across methods: %d", repetitions),
  sprintf("Monte Carlo scenario/method comparisons: %d", nrow(simulations)),
  sprintf("Maximum absolute analytic-versus-simulated coverage gap: %.6g", max(errors)),
  sprintf("Maximum pointwise binary Monte Carlo standard error: %.6g", max(simulations$coverage_mcse)),
  sprintf("Maximum block Gaussian mean/covariance scaled discrepancy: %.6g", reference_gap),
  sprintf("Maximum returned witness fractional gain discrepancy: %.6g", witness_gap),
  sprintf("Maximum normalized trust-region root residual: %.6g", solver_residual),
  sprintf("Minimum analytic robust coverage across finite scenario sweep: %.8f",
          min(vapply(scenarios, function(x) x$intervals$robust$coverage, numeric(1)))),
  sprintf("Minimum across random feasible covariance directions: %.8f", min(budget[, "sample_min"])),
  sprintf("Coverage at constructed minimax covariance: %.8f", min(budget[, "constructed_worst"])),
  sprintf("Maximum fixed-truth analytic-versus-simulated coverage gap: %.6g", max(stress_errors)),
  "All independent references, witnesses, monotonicity and calibration assertions passed."
)
review_acs <- run_review_acs(acs$counts)
withheld <- subset(review_acs, target == "withheld_county")
review <- run_review_comparisons(cchs, seed = seed + 2L, repetitions = repetitions)
review$partialPartition <- list(county = withheld$withheld_county, overlap = withheld$design_overlap,
                                varianceGain = withheld$known_covariance_gain)
review$fixedTruthCoverage <- subset(conditional, target == "area" &
  truth == "selected_area_plus_15pp" & method == "robust")$analytic_coverage
metro <- read_acs_metro()
earlier_metro <- read_acs_metro(path = "inst/extdata/acs_metro_b17001_2019.csv")
review$metro <- run_review_metro(metro, repetitions, seed + 3L)
run_review_vintage(metro, earlier_metro)
run_review_refits(cchs, metro, earlier_metro, seed + 6L, default_radius)
run_rank_example()
write_report(cchs, observed, sensitivity, unname(summaries), scenarios, simulations,
             conditional, do.call(rbind, witness_rows), do.call(rbind, direction_rows),
             checks, seed, repetitions, default_radius, review)
cat(checks, sep = "\n")
