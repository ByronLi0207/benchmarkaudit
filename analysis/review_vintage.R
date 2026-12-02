# Transfer only the observed design-overlap budget from the earlier ACS release.
run_review_vintage <- function(metro) {
  earlier <- read_acs_metro(path = "inst/extdata/acs_metro_b17001_2019.csv")
  stopifnot(identical(earlier$county_fips, metro$county_fips),
            identical(earlier$component_fips, metro$component_fips),
            identical(earlier$shares, metro$shares))
  design <- metro$design
  fitted <- local_fit(design)
  targets <- list(delaware_total = rep(1, length(design$y)), new_castle_county = metro$shares)
  budgets <- c(transferred = earlier$design$raw_overlap * (design$raw_se / design$s),
               matched = design$overlap,
               outside_prior_bound = design$raw_se / design$s,
               physical_maximum = 1)
  rows <- do.call(rbind, lapply(names(targets), function(id) {
    target <- targets[[id]]
    do.call(rbind, lapply(names(budgets), function(rule) {
      radius <- budgets[[rule]]
      interval <- robust_interval(fitted, design$z, design$w, design$s, target, radius)
      spec <- list(a = drop(crossprod(fitted$gain, target - interval$benchmark_weight * design$w)),
                   b = interval$benchmark_weight)
      error_variance <- affine_error(design, target, spec, design$c)$var
      data.frame(target = id, budget_rule = rule,
                 earlier_window = "2015-2019", evaluation_window = "2020-2024",
                 earlier_replicates = earlier$replicate_count, evaluation_replicates = metro$replicate_count,
                 earlier_design_overlap = earlier$design$raw_overlap, evaluation_design_overlap = design$raw_overlap,
                 radius = radius, evaluation_effective_overlap = design$overlap,
                 contains_evaluation_overlap = radius >= design$overlap,
                 width_people = 2000 * interval$half_width,
                 analytic_coverage = normal_coverage(interval$half_width, error_variance))
    }))
  }))
  stopifnot(all(rows$analytic_coverage[rows$contains_evaluation_overlap] >= nominal - 1e-10))
  roundtrip_csv(rows, "review_acs_metro_vintage.csv")
  cat("PASS nonoverlapping ACS releases preserve the metro partition and matched coverage checks.\n")
  invisible(rows)
}
