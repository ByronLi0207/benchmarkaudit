if (!identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  library(benchmarkaudit)
}

check <- function(actual, expected, tolerance = 1e-8) {
  stopifnot(isTRUE(all.equal(actual, expected, tolerance = tolerance)))
}

regions <- data.frame(area = c("North", "South"), estimate = c(1200, 850),
                      se = c(30, 40))
total <- 2075
radius <- 0.3
level <- 0.9
result <- audit_table(regions, total, 40, radius, level)

# Compute the audit from the GLS information of two unbiased totals over
# the admissible correlations. This does not use the package's audit solver.
local_variance <- 30^2 + 40^2
covariance <- function(rho) {
  matrix(c(local_variance, rho * 50 * 40, rho * 50 * 40, 40^2), 2)
}
gls_gain <- function(rho) {
  1 - 1 / (local_variance * sum(solve(covariance(rho), c(1, 1))))
}
correlations <- seq(-radius, radius, length.out = 2001)
check(result$audit$local_variance, local_variance)
check(result$audit$independent_gain, gls_gain(0))
check(result$audit$guaranteed_gain, min(vapply(correlations, gls_gain, 0.0)))

# For each candidate weight, evaluate its error variance at both ends of the
# correlation range. The variance is linear in correlation for fixed weights.
weights <- seq(0, 1, length.out = 20001)
worst_risk <- vapply(weights, function(weight) {
  coefficients <- c(1 - weight, weight)
  max(sum(coefficients * (covariance(-radius) %*% coefficients)),
      sum(coefficients * (covariance(radius) %*% coefficients)))
}, 0.0)
best <- which.min(worst_risk)
center <- (1 - weights[best]) * 2050 + weights[best] * total
margin <- qnorm((1 + level) / 2) * sqrt(worst_risk[best])
stopifnot(abs(result$interval$benchmark_weight - weights[best]) <= 0.00005,
          abs(result$interval$lower - (center - margin)) < 0.002,
          abs(result$interval$upper - (center + margin)) < 0.002)
check(result$interval$sd^2, worst_risk[best])
cat("PASS table audit and interval agree with GLS and a weight grid\n")

# Equal standard errors give equal weights and the adopted variance is
# 50^2 * (1 + radius) / 2 at the worst-case correlation.
comparison <- audit_table(regions, total, 50, radius = 0.6)
centers <- c(2050, total, (2050 + total) / 2)
half_widths <- qnorm(0.975) * c(50, 50, 50 * sqrt(0.8))
check(comparison$comparison$lower, centers - half_widths)
check(comparison$comparison$upper, centers + half_widths)
check(comparison$comparison$width, 2 * half_widths)
check(comparison$width_reduction, 1 - sqrt(0.8))

brief <- capture.output(print(comparison))
stopifnot(grepl("radius 0.6", brief[1], fixed = TRUE),
          any(grepl("10.56% narrower", brief, fixed = TRUE)),
          any(grepl("lower bound on variance reduction is 20.00%", brief, fixed = TRUE)),
          !any(grepl("zero_gain_feasible", brief, fixed = TRUE)))
details <- capture.output(print(comparison, details = TRUE))
stopifnot(comparison$audit$zero_gain_feasible,
          comparison$audit$zero_gain_radius == 1,
          any(grepl("Zero gain is unattainable at this radius", details, fixed = TRUE)),
          any(grepl("zero_gain_feasible", details, fixed = TRUE)))

# Endpoint spacing can exceed the entire modeled width at a large center.
large_center <- audit_table(data.frame(estimate = 1e200, se = 2e-162),
                            1e200, 2e-162, radius = 0.6)
check(large_center$comparison$width / (2 * qnorm(0.975) * 2e-162),
      c(1, 1, sqrt(0.8)))
check(large_center$width_reduction, 1 - sqrt(0.8))
cat("PASS table compares widths and keeps zero-gain diagnostics in the detailed printout\n")

test_matching_totals_print_model_choice <- function() {
  matched <- audit_table(regions, sum(regions$estimate), 80, radius = 1)
  output <- capture.output(print(matched))
  stopifnot(output[1] == paste("The regional sum equals the benchmark estimate.",
                              "Check for prior benchmarking."),
            output[2] == "At overlap radius 1, the model selects the direct total.")

  distinct <- audit_table(regions, sum(regions$estimate) + 0.00001, 80, radius = 1)
  output <- capture.output(print(distinct))
  stopifnot(output[1] == "At overlap radius 1, use the direct total.",
            !any(grepl("Check for prior benchmarking", output, fixed = TRUE)))
}
test_matching_totals_print_model_choice()
cat("PASS matching point estimates prompt a check for prior benchmarking\n")

check_discrepant_totals <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("area,estimate,se,period", "North,42500,650,2025",
               "Central,58100,790,2025", "South,36800,540,2025"), path)
  mismatched <- audit_table(path, 158900, 1000, radius = 0.6)
  output <- capture.output(print(mismatched))
  if (!grepl("Check the period and coverage before choosing a total", output[1], fixed = TRUE)) {
    stop("Expected a coverage check before relying on far-apart totals. Got: ", output[1])
  }
  stopifnot(!any(grepl("use a weighted total", output, fixed = TRUE)),
            any(grepl("95% confidence intervals", output, fixed = TRUE)))

  csv <- capture.output(utils::write.csv(audit_row(mismatched, "people"), row.names = FALSE))
  exported <- utils::read.csv(text = csv)
  stopifnot(exported$choice == "review", exported$units == "people")
  check(exported$adopted_center, mismatched$interval$center, tolerance = 1e-12)
  check(exported$benchmark_weight, mismatched$interval$benchmark_weight, tolerance = 1e-12)

  # A gap of 5000 exceeds three difference SEs at radius zero but not at 0.6.
  bounded <- capture.output(print(audit_table(path, 142400, 1000, radius = 0.6)))
  independent <- capture.output(print(audit_table(path, 142400, 1000, radius = 0)))
  stopifnot(bounded[1] == "At overlap radius 0.6, use a weighted total.",
            grepl("Check the period and coverage", independent[1], fixed = TRUE))
}
check_discrepant_totals()
cat("PASS far-apart totals require review in both print and CSV export\n")

for (case in list(c(40, 1, 0.36), c(80, 0, 0), c(50, 0, 0))) {
  boundary <- audit_table(regions, total, case[1], radius = 1)
  check(boundary$interval$benchmark_weight, case[2])
  check(boundary$audit$guaranteed_gain, case[3])
  values <- (1 - case[2]) * c(2050, 50) + case[2] * c(total, case[1])
  check(c(boundary$interval$center, boundary$interval$sd), values)
  check(boundary$width_reduction, 1 - values[2] / 50)
  choice <- if (case[2] == 1) "use the benchmark alone" else "use the direct total"
  stopifnot(grepl(choice, capture.output(print(boundary))[1], fixed = TRUE))
}
single <- audit_table(data.frame(ESTIMATE = 1200, SE = 30), total, 40, radius)
check(single$audit$local_variance, 900)
with_exact_region <- audit_table(data.frame(estimate = c(1200, 850), se = c(0, 30)),
                                 total, 40, radius)
check(with_exact_region$interval$sd, single$interval$sd)

table_error <- function(expr, ...) {
  error <- tryCatch({force(expr); NULL}, error = identity)
  stopifnot(inherits(error, "error"))
  for (message in c(...)) {
    if (!grepl(message, conditionMessage(error), fixed = TRUE)) {
      stop("Expected ", message, " in: ", conditionMessage(error))
    }
  }
}

check_csv <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  write_csv <- function(text) writeBin(charToRaw(enc2utf8(text)), path)

  write_csv("area,estimate,se\r\nNorth,1200,30\r\n\r\nSouth,850")
  table_error(audit_table(path, total, 40, radius), "line 4", "column 'se'")
  write_csv("\ufeff\r\narea,estimate\r\nNorth,1200\r\n")
  table_error(audit_table(path, total, 40, radius), "line 2", "column 'se'")
  write_csv('area,estimate,se\nNorth,"1,20",30\n')
  table_error(audit_table(path, total, 40, radius), "line 2", "column 'estimate'")
  write_csv("area,estimate,se\nNorth,1,200,30\n")
  table_error(audit_table(path, total, 40, radius), "line 2", "column 4")
  write_csv('area,estimate,se\nNorth,"1,200"3,30\n')
  table_error(audit_table(path, total, 40, radius), "line 2", "column 2")
  write_csv('area,estimate,se\nNorth,1200,"1,030.50"')
  scaled <- audit_table(path, total, 40, radius)
  check(scaled$audit$local_variance, 1030.5^2)
  write_csv("area,estimate,se\nNorth,1200,30\nNorth,850,40\n")
  table_error(audit_table(path, total, 40, radius), "line 3", "column 'area'")

  write_csv(paste0('\ufeff\r\n ArEa ,\u00a0SE\u00a0,\u202fEstimate\u202f,notes\r\n\r\n\u00a0\r\n',
                   '"North, district",30,\u00a0"1,200"\u00a0,"Revised ""frame"""\r\n',
                   'South,4e1,850,\r\n'))
  check(audit_table(path, total, 40, radius, level), result)

  write_csv("area,estimate,se,notes\r\nNorth,1200,30,final\r\n\r\nSouth,850,,pending\r\n")
  table_error(audit_table(path, total, 40, radius), "line 4", "column 'se'",
              "missing", "enter a finite, nonnegative number")

  utils::write.csv(data.frame(estimate = c(1200, NA), se = c(30, 40)), path, row.names = FALSE)
  table_error(audit_table(path, total, 40, radius), "line 3", "column 'estimate'",
              "missing", "enter a finite number")

  writeBin(c(charToRaw('area,estimate,se\r\n\r\nNorth,"1,200",30'), as.raw(0L),
             charToRaw('bad\r\n')), path)
  table_error(audit_table(path, total, 40, radius), "line 3", "column 3", "NUL", "re-export")
  writeBin(c(charToRaw('area,estimate,se\r\nNorth,'), as.raw(0L), charToRaw(',30')), path)
  table_error(audit_table(path, total, 40, radius), "line 2", "column 2", "NUL", "re-export")

  writeBin(c(charToRaw(enc2utf8('area,estimate,se,notes\r\nNorth,\u00a0"1,200"\u00a0,30,')),
             as.raw(255L), charToRaw('\r\n')), path)
  table_error(audit_table(path, total, 40, radius), "line 2", "column 4", "UTF-8", "re-export")
}

check_csv()

test_semicolon_csv_points_to_delimiter <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("area;estimate;se", "North;1200;30"), path)
  table_error(audit_table(path, total, 40, radius), basename(path), "line 1", "column 1",
              "semicolon", "Re-export as a comma-separated CSV")

  writeBin(charToRaw(enc2utf8('\ufeff\r\n"area";"estimate";"moe"\r\nNorth;1200;3,5\r\n')), path)
  table_error(audit_table(path, total, 40, radius), basename(path), "line 2", "column 1",
              "semicolon", "Re-export as a comma-separated CSV", "decimal point")

  writeLines(c('area,estimate,se,notes;status,"notes;extra"',
               'North,1200,30,published,"first; final"', 'South,850,40,,""'), path)
  check(audit_table(path, total, 40, radius, level), result)
}
test_semicolon_csv_points_to_delimiter()
cat("PASS semicolon CSV headers explain how to export comma-delimited input\n")

test_missing_regional_columns_are_reported_together <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("area,count,margin", "North,1200,30"), path)
  table_error(audit_table(path, total, 40, radius), basename(path), "line 1",
              "required columns are missing", "'estimate'", "either 'se' or 'moe'")
}
test_missing_regional_columns_are_reported_together()
cat("PASS missing regional estimate and uncertainty columns are reported together\n")

check(audit_table(data.frame(area = regions$area, estimate = c("\u00a0 1200\u00a0", "850"),
                             se = c("30", "\u202f40\u202f")), total, 40, radius, level), result)
table_error(audit_table(data.frame(estimate = 1200, SE = NA), total, 40, radius),
            "row 1", "column 'se'", "missing", "enter a finite, nonnegative number")
table_error(audit_table(data.frame(estimate = 1200, se = -30), total, 40, radius),
            "row 1", "column 'se'")
table_error(audit_table(data.frame(estimate = 1200, se = 0), total, 40, radius),
            "row 1", "column 'se'")
table_error(audit_table(data.frame(estimate = 1200, SE = 30, se = 40), total, 40, radius),
            "header", "column 'se'")
cat("PASS table input handles spreadsheet CSVs and reports bad fields\n")

test_report_preamble_points_to_header <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  writeLines(c("Filename:  sahie_2024.csv", "",
               "Model-based Small Area Health Insurance Estimates, 2024",
               "area,estimate,moe", "48001,6620,595"), path)
  table_error(audit_table(path, 6620, 500, radius = 1), path, "line 1", "column 1",
              "expected a CSV header with estimate and either se or moe",
              "remove any report text above the header")
}
test_report_preamble_points_to_header()
cat("PASS a report preamble points to the expected CSV header\n")

check_canonical_area_ids <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  areas <- c("Qu\u00e9bec", "Que\u0301bec")
  writeLines(enc2utf8(c("area,estimate,se", paste(areas, "12,5", sep = ","))), path,
             useBytes = TRUE)
  display_label <- enc2native(areas[2L])
  table_error(audit_table(path, 12, 7, .6), path, "line 3", "column 'area'",
              "duplicate region identifier", display_label, "use one row per region", "line 2")
  table_error(audit_table(data.frame(area = areas, estimate = 12, se = 5), 12, 7, .6),
              "row 2", "column 'area'", "duplicate region identifier", "row 1")
}
check_canonical_area_ids()
cat("PASS canonically equivalent area identifiers are duplicates\n")

check_csv_number_grouping <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  grouped <- c("1,250" = 1250, "12,480" = 12480, "1,250.5" = 1250.5,
               "+123,450" = 123450, "-1,005,007.5" = -1005007.5)
  for (field in names(grouped)) {
    estimate <- grouped[[field]]
    writeLines(c("estimate,se", sprintf('"%s","1,250.5"', field)), path)
    actual <- withCallingHandlers(
      audit_table(path, estimate, 100, .4),
      warning = function(warning) stop(conditionMessage(warning), call. = FALSE)
    )
    expected <- audit_table(data.frame(estimate = estimate, se = 1250.5), estimate, 100, .4)
    stopifnot(identical(actual, expected))
  }

  for (field in c("012,345", "0,125", "1,25", "12,34,567", "1,2500")) {
    writeLines(c("estimate,se", sprintf('"%s",0.44', field)), path)
    table_error(audit_table(path, 0, .7, .4), path, "line 2", "column 'estimate'",
                field, "1,250", "use a decimal point")
  }
  writeLines(c("area,estimate,se", 'North,52.4,"0,420"', 'South,47.6,"0,440"'), path)
  table_error(audit_table(path, 100.2, .7, .4), path, "line 2", "column 'se'",
              "0,420", "use a decimal point", "0.420")
  writeLines(c("area,estimate,se", "North,52.4,0.420", "South,47.6,0.440"), path)
  stopifnot(abs(audit_table(path, 100.2, .7, .4)$audit$local_variance -
                  (0.420^2 + 0.440^2)) < 1e-12)
  table_error(audit_table(data.frame(estimate = "-0,420", se = .44), 0, .7, .4),
              "row 1", "column 'estimate'", "-0,420", "use a decimal point", "-0.420")
}
check_csv_number_grouping()
cat("PASS CSV numbers accept thousands separators and report malformed grouping\n")

check_missing_csv_area <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  areas <- data.frame(area = c("Nord", NA), estimate = c(12, 12), se = c(5, 5))
  utils::write.csv(areas, path, row.names = FALSE)
  table_error(audit_table(path, 12, 7, .6), path, "line 3", "column 'area'",
              "identifier is missing", "enter a nonempty, unique identifier")
  table_error(audit_table(areas, 12, 7, .6), "row 2", "column 'area'", "identifier is missing")
  areas$area[2L] <- "NA"
  utils::write.csv(areas, path, row.names = FALSE)
  stopifnot(identical(audit_table(path, 12, 7, .6), audit_table(areas, 12, 7, .6)))
}
check_missing_csv_area()
cat("PASS an unquoted CSV NA is missing and a quoted NA is an area label\n")

# Invert the central probability by integrating the normal density, without
# using the package's quantile formula. The test uses published Delaware MOEs.
cutoff_by_area <- function(level) {
  uniroot(function(z) integrate(dnorm, -z, z)$value - level,
          c(0, 5), tol = 1e-13)$root
}
acs_moe <- c(1744, 3356, 2202)
acs_se <- acs_moe / cutoff_by_area(0.90)
check(moe_to_se(acs_moe), acs_se, tolerance = 1e-12)
check(moe_to_se(c(0, 4214), level = 0.95), c(0, 4214 / cutoff_by_area(0.95)),
      tolerance = 1e-12)
table_error(moe_to_se(c(20, -1)), "moe", "nonnegative")
table_error(moe_to_se(20, level = 90), "level", "between zero and one")
table_error(moe_to_se(NA_real_), "moe", "finite")

check_moe_csv <- function() {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  write_csv <- function(text) writeBin(charToRaw(enc2utf8(text)), path)
  benchmark_se <- 4214 / cutoff_by_area(0.90)
  write_csv(paste0('\ufeff\r\n ArEa , EstIMate , " MoE ",release\r\n',
                   '"Kent County, Delaware","19,447","1,744",2020-2024\r\n\r\n',
                   '"New Castle County, Delaware","56,931","3,356",2020-2024\r\n',
                   '"Sussex County, Delaware","27,441","2,202",2020-2024\r\n'))
  audited <- audit_table(path, 103819, benchmark_se, 1)
  check(audited$audit$local_variance, sum(acs_se^2), tolerance = 1e-12)
  check(audited$comparison$width[1], 2 * cutoff_by_area(0.95) * sqrt(sum(acs_se^2)),
        tolerance = 1e-12)
  audited_95 <- audit_table(path, 103819, benchmark_se, 1, moe_level = 0.95)
  check(audited_95$comparison$width[1], 2 * sqrt(sum(acs_moe^2)), tolerance = 1e-12)
  table_error(audit_table(path, 103819, benchmark_se, 1, moe_level = NA_real_), "moe_level")

  write_csv("area,estimate,moe\r\nKent,19447,1744\r\n\r\nSussex,27441,\r\n")
  table_error(audit_table(path, 103819, benchmark_se, 1), path,
              "line 4", "column 'moe'", "value is missing", "enter a finite, nonnegative number")
  write_csv('area,estimate,moe\nKent,19447,"1,74"\n')
  table_error(audit_table(path, 103819, benchmark_se, 1), path,
              "line 2", "column 'moe'", "1,74", "use a decimal point")
  write_csv("area,estimate,moe,MOE\nKent,19447,1744,1744\n")
  table_error(audit_table(path, 103819, benchmark_se, 1), path,
              "line 1", "column 'moe'", "duplicate column")
}

check_moe_csv()
check(audit_table(transform(regions, moe = "unused"), total, 40, radius, level), result)
check(audit_table(data.frame(estimate = regions$estimate, moe = c(0, 164.485362695147)),
                  total, 40, radius)$audit$local_variance, 100^2)
table_error(audit_table(data.frame(estimate = 1200, moe = 0), total, 40, radius),
            "row 1", "column 'moe'", "must be positive")
cat("PASS ACS margins agree with independent normal integration and report bad MOE fields\n")

# Equal variances of 2500 give equal weights. At correlation 0.6 their
# average has variance 2000, so the expected row follows in closed form.
exported <- audit_row(audit_table(regions, total, 50, radius = 0.6, level = 0.9),
                      units = "people, all ages")
direct_margin <- cutoff_by_area(0.9) * 50
adopted_margin <- cutoff_by_area(0.9) * sqrt(2000)
expected <- data.frame(
  choice = "weighted", radius = 0.6, level = 0.9, units = "people, all ages",
  direct_lower = 2050 - direct_margin, direct_upper = 2050 + direct_margin,
  direct_width = 2 * direct_margin,
  benchmark_lower = 2075 - direct_margin, benchmark_upper = 2075 + direct_margin,
  benchmark_width = 2 * direct_margin,
  adopted_lower = 2062.5 - adopted_margin, adopted_upper = 2062.5 + adopted_margin,
  adopted_width = 2 * adopted_margin,
  width_reduction = 1 - sqrt(2000 / 2500),
  variance_reduction_lower_bound = 1 - 2000 / 2500,
  adopted_center = 2062.5,
  benchmark_weight = 0.5
)
stopifnot(identical(class(exported), "data.frame"), nrow(exported) == 1L)
check(exported, expected, tolerance = 1e-12)

csv <- capture.output(utils::write.csv(exported, row.names = FALSE))
stopifnot(length(csv) == 2L)
check(utils::read.csv(text = csv), exported, tolerance = 1e-12)

direct <- audit_row(audit_table(regions, total, 80, radius = 1))
benchmark_only <- audit_row(audit_table(regions, total, 40, radius = 1))
stopifnot(identical(direct$units, NA_character_), direct$choice == "direct",
          direct$adopted_width == direct$direct_width,
          benchmark_only$choice == "benchmark",
          benchmark_only$adopted_width == benchmark_only$benchmark_width)
table_error(audit_row(data.frame()), "result of audit_table()")
table_error(audit_row(result, units = " "), "units", "nonempty")
cat("PASS table export matches an analytic interval and round-trips as one CSV row\n")
