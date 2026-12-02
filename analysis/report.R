# Deterministic validation tables. The explorer reads full-precision validation values.

pct <- function(value, digits = 2) sprintf(paste0("%.", digits, "f%%"), 100 * value)
people <- function(value) format(round(value), big.mark = ",", scientific = FALSE, trim = TRUE)

json_string <- function(value) encodeString(enc2utf8(value), quote = '"', na.encode = FALSE)
json_value <- function(value) {
  if (is.null(value) || (length(value) == 1L && is.atomic(value) && is.na(value))) {
    return("null")
  }
  if (is.list(value)) {
    entries <- vapply(value, json_value, character(1))
    if (length(value) && !is.null(names(value))) {
      return(paste0("{", paste(paste0(json_string(names(value)), ":", entries), collapse = ","), "}"))
    }
    return(paste0("[", paste(entries, collapse = ","), "]"))
  }
  stopifnot(length(value) == 1L)
  if (is.character(value)) return(json_string(value))
  if (is.logical(value)) return(if (value) "true" else "false")
  if (!is.finite(value)) return("null")
  format(value, digits = 16, scientific = FALSE, trim = TRUE, decimal.mark = ".")
}

roundtrip_csv <- function(table, filename) {
  write.csv(table, file.path("validation", filename), row.names = FALSE, na = "")
}

flatten_frontier <- function(scenarios) {
  do.call(rbind, lapply(scenarios, function(row) {
    do.call(rbind, lapply(methods_order, function(method) {
      item <- row$intervals[[method]]
      data.frame(target = row$target, direction = row$direction, radius = row$r,
                 explained_share_bound = row$r^2, method = method,
                 independent_gain = row$independentGain, guaranteed_gain = row$guaranteedGain,
                 oracle_gain = row$oracleGain, local_variance = row$localVariance,
                 robust_weight = row$robustWeight, coverage = item$coverage,
                 analytic_certain = item$analyticCertain, width_people = item$length,
                 minimum_robust_coverage = if (method == "robust") item$minCoverage else NA_real_,
                 lower_people = if (method == "robust") item$lower else NA_real_,
                 upper_people = if (method == "robust") item$upper else NA_real_)
    }))
  }))
}

write_report <- function(cchs, observed, sensitivity, targets, scenarios, simulations,
                         conditional, witnesses, directions, checks, seed, repetitions, radius, review) {
  empirical <- subset(observed$design, case == "acs_count")
  rate <- subset(observed$design, case == "acs_rate")
  roundtrip_csv(flatten_frontier(scenarios), "frontier.csv")
  roundtrip_csv(simulations, "simulation.csv")
  roundtrip_csv(conditional, "conditional_stress.csv")
  roundtrip_csv(witnesses, "witnesses.csv")
  roundtrip_csv(directions, "directions.csv")
  roundtrip_csv(sensitivity, "sensitivity.csv")
  roundtrip_csv(cchs$published, "published_margins.csv")
  roundtrip_csv(observed$design, "acs_design.csv")
  roundtrip_csv(observed$covariance, "acs_covariance.csv")
  roundtrip_csv(observed$intervals, "acs_intervals.csv")
  roundtrip_csv(observed$sensitivity, "acs_design_sensitivity.csv")
  writeLines(checks, "validation/checks.txt")
  data <- list(
    nominal = nominal, defaultRadius = radius, defaultTarget = "total",
    defaultDirection = "cancellation", defaultCompareDirection = "opposite",
    seed = seed, replications = repetitions, targets = targets,
    directions = list(
      list(id = "cancellation", label = "Cancellation direction",
           description = "The direction that reaches zero variance gain with the least overlap."),
      list(id = "opposite", label = "Opposite direction",
           description = "The sign-reversed cancellation direction at the same overlap."),
      list(id = "independence-worst", label = "Worst for independence",
           description = "The direction that maximizes the error variance of the independence estimator.")),
    scenarios = unname(scenarios), review = review,
    cchs = list(benchmark = cchs$published$aggregate, regionalSum = cchs$published$regional_sum,
                areas = cchs$published$areas, gap = cchs$published$difference,
                roundingTolerance = cchs$published$rounding_tolerance),
    acs = list(
      label = "ACS Delaware · Matched design replicates",
      overlap = empirical$overlap, diagonalOverlap = empirical$overlap_if_only_D_diagonalized,
      description = "Released poverty counts at the state and county levels. The three counties form the state partition.",
      note = "The state count and all its matched replicates equal the county sums. Keeping the cross-covariance but removing county correlations changes the implied overlap; the observed count benchmark is an exact duplicate.",
      source = list(label = "U.S. Census Bureau variance replicate tables",
                    url = "https://www.census.gov/programs-surveys/acs/data/variance-tables.html"),
      checks = list(list(label = "Matched replicates", value = as.character(empirical$replicate_count)),
                    list(label = "Maximum absolute county error correlation", value = pct(empirical$max_absolute_area_correlation)),
                    list(label = "Derived rate overlap (fixed weights)", value = sprintf("%.9f", rate$overlap))))
  )
  writeLines(paste0("window.benchmarkAudit = ", json_value(data), ";"), "docs/data.js", useBytes = TRUE)
}
