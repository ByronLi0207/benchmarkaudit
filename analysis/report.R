# Deterministic tables and figures. The explorer reads full-precision validation values.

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
                 robust_weight = row$robustWeight, coverage = item$coverage, width_people = item$length,
                 minimum_robust_coverage = if (method == "robust") item$minCoverage else NA_real_,
                 lower_people = if (method == "robust") item$lower else NA_real_,
                 upper_people = if (method == "robust") item$upper else NA_real_)
    }))
  }))
}

render_hero <- function(group, default, empirical, simulations) {
  size_x <- 1240
  size_y <- 490
  x <- function(r) 85 + 600 * r
  y <- function(p) 359 - 203 * (p - .80) / .20
  path <- function(method) {
    paste(vapply(group, function(row) {
      sprintf("%.2f,%.2f", x(row$r), y(row$intervals[[method]]$coverage))
    }, character(1)), collapse = " ")
  }
  sim <- subset(simulations, target == "total" & direction == "cancellation" & radius == default$r)
  sim_ind <- sim$simulated_coverage[sim$method == "independent"]
  sim_joint <- sim$simulated_coverage[sim$method == "oracle"]
  levels <- seq(.80, 1, by = .05)
  ticks <- seq(0, 1, by = .25)
  writing <- c(
    sprintf('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" role="img" aria-labelledby="title desc">', size_x, size_y),
    '<title id="title">Benchmark overlap can create false precision</title>',
    sprintf('<desc id="desc">In the default modeled case, independence implies %s posterior variance reduction. The minimum with known covariance is %s. The selected direction also leads to %s simulated coverage under independence and %s under joint modeling.</desc>',
            pct(default$independentGain), pct(default$guaranteedGain), pct(sim_ind), pct(sim_joint)),
    '<rect width="1240" height="490" rx="20" fill="#f5f0e7"/>',
    '<g font-family="Arial,Helvetica,sans-serif" fill="#2f1b2c">',
    '<text x="34" y="37" font-size="14" font-weight="700" letter-spacing="1.6" fill="#8c2d51">BENCHMARK OVERLAP AUDIT</text>',
    '<text x="34" y="80" font-family="Georgia,serif" font-size="37">One survey. Two estimates.</text>',
    sprintf('<text x="35" y="108" font-size="15" fill="#625360">Provincial total · Community belonging · Scenario r = %.2f · r² = %s</text>',
            default$r, pct(default$r^2)),
    '<rect x="30" y="126" width="720" height="321" rx="13" fill="#fffaf3" stroke="#daccbc"/>',
    '<rect x="768" y="126" width="442" height="321" rx="13" fill="#fffaf3" stroke="#daccbc"/>',
    '<text x="48" y="150" font-size="16" font-weight="700">Analytic interval coverage along the cancellation direction</text>',
    sprintf('<line x1="%.2f" x2="%.2f" y1="%.2f" y2="%.2f" stroke="%s" stroke-dasharray="%s"/>',
            x(0), x(1), y(levels), y(levels), ifelse(abs(levels - nominal) < 1e-8, "#92788b", "#e9e0d8"),
            ifelse(abs(levels - nominal) < 1e-8, "6 4", "0")),
    sprintf('<text x="77" y="%.2f" text-anchor="end" font-size="11">%s</text>', y(levels) + 4, pct(levels, 0)),
    sprintf('<text x="%.2f" y="379" text-anchor="middle" font-size="11">%.2f</text>', x(ticks), ticks),
    sprintf('<line x1="%.2f" x2="%.2f" y1="%.2f" y2="%.2f" stroke="#b49cab" stroke-dasharray="3 4"/>',
            x(default$r), x(default$r), y(1), y(.8)),
    sprintf('<polyline fill="none" stroke="#982d57" stroke-width="3.4" points="%s"/>', path("independent")),
    sprintf('<polyline fill="none" stroke="#17645b" stroke-width="3.4" points="%s"/>', path("oracle")),
    sprintf('<circle cx="%.2f" cy="%.2f" r="5.7" fill="%s" stroke="white"/>',
            x(default$r), y(c(default$intervals$independent$coverage, default$intervals$oracle$coverage)),
            c("#982d57", "#17645b")),
    '<text x="387" y="401" text-anchor="middle" font-size="13">Sampling-error overlap r</text>',
    '<text x="66" y="428" font-size="13" font-weight="700" fill="#982d57">Assume independence</text>',
    '<text x="242" y="428" font-size="13" font-weight="700" fill="#17645b">Known covariance</text>',
    sprintf('<text x="447" y="428" font-size="13" fill="#625360">Dashed line marks %s nominal</text>', pct(nominal, 0)),
    '<text x="795" y="157" font-size="18" font-weight="700">Posterior variance saved</text>',
    '<text x="795" y="180" font-size="13" fill="#625360">Relative to the regional-only posterior variance</text>',
    '<text x="795" y="219" font-size="14" font-weight="700" fill="#982d57">Claim under independence</text>',
    sprintf('<text x="795" y="270" font-family="Georgia,serif" font-size="50" fill="#982d57">%s</text>', pct(default$independentGain)),
    '<text x="795" y="304" font-size="14" font-weight="700" fill="#17645b">Minimum with known covariance</text>',
    sprintf('<text x="795" y="355" font-family="Georgia,serif" font-size="50" fill="#17645b">%s</text>', pct(default$guaranteedGain)),
    '<text x="795" y="383" font-size="13" fill="#625360">Over all covariances within the selected budget.</text>',
    sprintf('<text x="795" y="420" font-size="13" fill="#625360">Simulated coverage at the marker is %s vs %s.</text>', pct(sim_ind), pct(sim_joint)),
    sprintf('<text x="34" y="471" font-size="12" fill="#625360">ACS replicate check: the released state count and its %d replicates equal the sums of the matching county values.</text>',
            empirical$replicate_count),
    '</g></svg>'
  )
  writeLines(writing, "validation/hero.svg", useBytes = TRUE)
}

render_sensitivity <- function(sensitivity) {
  frame <- sensitivity[sensitivity$radius == .70, ]
  paints <- c("#982d57", "#17645b", "#916227")
  upper <- max(.1, ceiling(max(frame$robust_width_saving) / .05) * .05)
  ticks <- seq(0, upper, length.out = 5)
  y <- function(p) 331 - 231 * p / upper
  panel <- function(id, left) {
    values <- frame[frame$target == id, ]
    correlations <- sort(unique(values$area_error_correlation))
    scales <- sort(unique(values$prior_sd_multiplier))
    x <- function(rho) left + 72 + 403 * (rho - min(correlations)) / diff(range(correlations))
    paths <- unlist(lapply(seq_along(scales), function(j) {
      part <- values[values$prior_sd_multiplier == scales[j], ]
      ordered <- part[order(part$area_error_correlation), ]
      points <- paste(sprintf("%.2f,%.2f", x(ordered$area_error_correlation),
                              y(ordered$robust_width_saving)), collapse = " ")
      c(sprintf('<polyline points="%s" stroke="%s" stroke-width="3" fill="none"/>', points, paints[j]),
        sprintf('<circle cx="%.2f" cy="%.2f" r="4.5" fill="%s"/>',
                x(ordered$area_error_correlation), y(ordered$robust_width_saving), paints[j]))
    }), use.names = FALSE)
    c(sprintf('<rect x="%d" y="59" width="520" height="329" rx="12" fill="#fffbf6" stroke="#daccbc"/>', left),
      sprintf('<text x="%d" y="84" font-size="17" font-weight="700">%s</text>', left + 22, values$target_label[1L]),
      sprintf('<line x1="%.2f" x2="%.2f" y1="%.2f" y2="%.2f" stroke="#e6dbd0"/>',
              x(min(correlations)), x(max(correlations)), y(ticks), y(ticks)),
      sprintf('<text x="%d" y="%.2f" text-anchor="end" font-size="12">%s</text>', left + 64, y(ticks) + 4, pct(ticks, 1)),
      sprintf('<text x="%.2f" y="351" text-anchor="middle" font-size="12">%.2f</text>', x(correlations), correlations),
      sprintf('<line x1="%.2f" x2="%.2f" y1="%.2f" y2="%.2f" stroke="#685d67" stroke-dasharray="5 4"/>',
              x(min(correlations)), x(max(correlations)), y(.05), y(.05)),
      paths,
      sprintf('<text x="%d" y="374" text-anchor="middle" font-size="13">Common area-error correlation</text>', left + 275))
  }
  scales <- sort(unique(frame$prior_sd_multiplier))
  writing <- c(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1116 465" role="img" aria-labelledby="title desc">',
    '<title id="title">Robust interval width sensitivity</title>',
    '<desc id="desc">Width savings by area-error correlation and prior scale, for the aggregate and largest region. The dashed line is an illustrative minimum useful saving.</desc>',
    '<rect width="1116" height="465" rx="15" fill="#f5f0e7"/>',
    '<g font-family="Arial,Helvetica,sans-serif" fill="#312331">',
    sprintf('<text x="26" y="35" font-size="21" font-weight="700">Robust interval width saved at a budget of r = %.2f</text>', frame$radius[1L]),
    panel("total", 26), panel("area", 570),
    sprintf('<text x="%d" y="421" font-weight="700" font-size="14" fill="%s">%.1f× prior SD</text>',
            seq(40, 300, by = 130), paints, scales),
    sprintf('<text x="40" y="444" font-size="13">Dashed line marks the illustrative %s minimum width saving.</text>', pct(.05, 0)),
    '</g></svg>'
  )
  writeLines(writing, "validation/sensitivity.svg", useBytes = TRUE)
}

write_report <- function(cchs, observed, sensitivity, targets, scenarios, simulations,
                         conditional, witnesses, directions, checks, seed, repetitions, radius) {
  group <- Filter(function(row) row$target == "total" && row$direction == "cancellation", scenarios)
  default <- Filter(function(row) abs(row$r - radius) < 1e-12, group)[[1L]]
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
  render_hero(group, default, empirical, simulations)
  render_sensitivity(sensitivity)
  data <- list(
    nominal = nominal, defaultRadius = radius, defaultTarget = "total",
    defaultDirection = "cancellation", defaultCompareDirection = "opposite",
    seed = seed, replications = repetitions, targets = targets,
    directions = list(
      list(id = "cancellation", label = "Cancellation direction",
           description = "The shortest covariance direction toward zero variance gain for this target."),
      list(id = "opposite", label = "Opposite direction",
           description = "The sign-reversed cancellation direction at the same overlap."),
      list(id = "independence-worst", label = "Worst for independence",
           description = "The direction that maximizes the error variance of the independence estimator.")),
    scenarios = unname(scenarios),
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
                    list(label = "Maximum county error correlation", value = pct(empirical$max_absolute_area_correlation)),
                    list(label = "Derived rate overlap (fixed weights)", value = sprintf("%.9f", rate$overlap))))
  )
  writeLines(paste0("window.benchmarkAudit = ", json_value(data), ";"), "docs/data.js", useBytes = TRUE)
}
