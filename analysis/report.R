# Deterministic validation tables. The explorer reads full-precision validation values.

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
                         conditional, witnesses, directions, checks, radius) {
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
  chart_scenarios <- lapply(unname(scenarios), function(row) {
    item <- row[c("target", "direction", "r", "independentGain", "guaranteedGain", "oracleGain")]
    item$intervals <- lapply(row$intervals[c("independent", "oracle", "robust")], function(interval) {
      interval[c("coverage", "analyticCertain")]
    })
    item
  })
  data <- list(
    nominal = nominal, defaultRadius = radius, defaultTarget = "total",
    defaultDirection = "cancellation", defaultCompareDirection = "opposite",
    targets = targets,
    directions = list(
      list(id = "cancellation", label = "Cancellation direction",
           description = "This pattern needs the least overlap for the published total to stop improving the selected estimate's precision."),
      list(id = "opposite", label = "Opposite direction",
           description = "This reverses the error pattern used for cancellation while keeping the amount of overlap the same."),
      list(id = "independence-worst", label = "Worst for independence",
           description = "At the same overlap, this pattern makes the estimate least precise if you assume the total's errors are unrelated to the regions' errors.")),
    scenarios = chart_scenarios
  )
  writeLines(paste0("window.benchmarkAudit = ", json_value(data), ";"), "docs/data.js", useBytes = TRUE)
}
