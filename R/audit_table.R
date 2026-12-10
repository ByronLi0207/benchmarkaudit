audit_table_error <- function(location, column, detail) {
  stop(location, ", column ", column, ": ", detail, call. = FALSE)
}

trim_audit_field <- function(values) {
  trimws(values, whitespace = "[\\h\\v]")
}

audit_csv_fields <- function(records) {
  pattern <- '\\G(?:\\h*"(?:[^"]|"")*"\\h*|[^",]*),'
  regmatches(records, gregexpr(pattern, records, perl = TRUE))
}

first_csv_nul_line <- function(path) {
  connection <- gzfile(path, "rb")
  on.exit(close(connection))
  line <- 1L
  previous_cr <- FALSE
  repeat {
    bytes <- readBin(connection, "raw", n = 65536L)
    if (!length(bytes)) return(NA_integer_)
    nul <- match(as.raw(0L), bytes)
    if (!is.na(nul)) bytes <- bytes[seq_len(nul - 1L)]
    cr <- bytes == as.raw(13L)
    lf <- bytes == as.raw(10L)
    line <- line + sum(cr) + sum(lf & !c(previous_cr, cr[-length(cr)]))
    if (!is.na(nul)) return(line)
    previous_cr <- cr[length(cr)]
  }
}

read_audit_csv <- function(path) {
  if (!file.exists(path) || dir.exists(path) || file.access(path, 4) != 0L) {
    stop("Cannot read regional CSV: ", path, call. = FALSE)
  }
  csv_line <- function(number) paste0(path, ", line ", number)
  warned <- FALSE
  lines <- withCallingHandlers(readLines(path, encoding = "UTF-8"), warning = function(warning) {
    warned <<- TRUE
    invokeRestart("muffleWarning")
  })
  # A missing final newline is harmless. Embedded NULs truncate fields.
  nul <- if (warned) first_csv_nul_line(path) else NA_integer_
  invalid <- which(!validUTF8(lines))[1L]
  if (!is.na(invalid) && (is.na(nul) || invalid <= nul)) {
    marker <- "\ufffd"
    record <- gsub(marker, "", lines[invalid], fixed = TRUE, useBytes = TRUE)
    record <- iconv(record, from = "UTF-8", to = "UTF-8", sub = marker)
    fields <- audit_csv_fields(paste0(record, ","))[[1L]]
    column <- match(TRUE, grepl(marker, fields, fixed = TRUE), nomatch = length(fields) + 1L)
    audit_table_error(csv_line(invalid), column, "invalid UTF-8; re-export the CSV as UTF-8")
  }
  if (!is.na(nul)) {
    column <- length(audit_csv_fields(lines[nul])[[1L]]) + 1L
    audit_table_error(csv_line(nul), column, "embedded NUL; re-export the CSV as UTF-8")
  }
  if (length(lines)) lines[1L] <- sub("^\ufeff", "", lines[1L])
  line_numbers <- which(nzchar(trim_audit_field(lines)))
  if (!length(line_numbers)) {
    audit_table_error(csv_line(1L), 1L, "add a CSV header with estimate and either se or moe")
  }

  # Consume fields in order and append a delimiter so a final empty field
  # is handled like any other. Quoted fields must end at the delimiter.
  records <- paste0(lines[line_numbers], ",")
  fields <- audit_csv_fields(records)
  matched <- vapply(fields, function(record) sum(nchar(record)), numeric(1))
  malformed <- which(matched != nchar(records))[1L]
  if (!is.na(malformed)) {
    audit_table_error(csv_line(line_numbers[malformed]),
                      length(fields[[malformed]]) + 1L,
                      "invalid CSV quoting; each record must fit on one line")
  }
  decode <- function(record) {
    values <- trim_audit_field(sub(",$", "", record))
    gsub('""', '"', sub('^"(.*)"$', '\\1', values), fixed = TRUE)
  }
  header <- decode(fields[[1L]])
  width <- lengths(fields)
  mismatch <- which(width != length(header))[1L]
  if (!is.na(mismatch)) {
    location <- csv_line(line_numbers[mismatch])
    if (width[mismatch] < length(header)) {
      column <- tolower(trim_audit_field(header[width[mismatch] + 1L]))
      audit_table_error(location, sQuote(column, q = FALSE),
                        "field is missing; supply one field per header column")
    }
    audit_table_error(location, length(header) + 1L,
                      "unexpected field; quote values containing commas")
  }
  if (length(fields) == 1L) {
    audit_table_error(csv_line(line_numbers[1L]), "'estimate'", "expected at least one region")
  }
  values <- decode(unlist(fields[-1L], use.names = FALSE))
  data <- as.data.frame(matrix(values, ncol = length(header), byrow = TRUE))
  names(data) <- header
  list(data = data, header = csv_line(line_numbers[1L]), rows = csv_line(line_numbers[-1L]))
}

audit_table_numbers <- function(values, rows, column, nonnegative = FALSE) {
  if (is.factor(values)) values <- as.character(values)
  text <- is.character(values) && is.null(dim(values))
  if (text) values <- trim_audit_field(values)
  original <- values
  if (text) {
    pattern <- paste0("^[+-]?(?:(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)",
                      "(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?$")
    values[!grepl(pattern, values, perl = TRUE)] <- NA_character_
    values <- suppressWarnings(as.numeric(gsub(",", "", values, fixed = TRUE)))
  }
  if (!is.numeric(values) || is.complex(values) || !is.null(dim(values))) {
    values <- rep(NA_real_, length(rows))
  }
  invalid <- !is.finite(values)
  if (nonnegative) invalid <- invalid | values < 0
  if (any(invalid)) {
    row <- which(invalid)[1L]
    detail <- if (nonnegative) "enter a finite, nonnegative number" else "enter a finite number"
    if (is.atomic(original) && is.null(dim(original)) &&
        (is.na(original[row]) || (text && toupper(original[row]) %in% c("", "NA", "N/A")))) {
      detail <- paste0("value is missing; ", detail)
    }
    audit_table_error(rows[row], column, detail)
  }
  values
}

moe_cutoff <- function(level, argument) {
  finite_vector(level, argument, 1L)
  if (level <= 0 || level >= 1) {
    stop(argument, " must be strictly between zero and one", call. = FALSE)
  }
  central_normal_cutoff(level)
}

moe_to_se <- function(moe, level = 0.90) {
  if (!is.numeric(moe) || is.complex(moe) || !is.null(dim(moe)) ||
      any(!is.finite(moe) | moe < 0)) {
    stop("moe must be a numeric vector of finite, nonnegative margins of error", call. = FALSE)
  }
  se <- moe / moe_cutoff(level, "level")
  if (any(!is.finite(se))) {
    stop("Converted standard error is out of numeric range; rescale the margins of error",
         call. = FALSE)
  }
  se
}

audit_table <- function(regions, benchmark, benchmark_se, radius, level = 0.95, moe_level = 0.90) {
  if (is.character(regions) && length(regions) == 1L && !is.na(regions)) {
    input <- read_audit_csv(regions)
  } else if (is.data.frame(regions)) {
    input <- list(data = regions, header = "header", rows = paste("row", seq_len(nrow(regions))))
  } else {
    stop("regions must be a data frame or a CSV path", call. = FALSE)
  }

  columns <- tolower(trim_audit_field(sub("^\ufeff", "", names(input$data))))
  uncertainty <- if ("moe" %in% columns && !"se" %in% columns) "moe" else "se"
  for (column in c("estimate", uncertainty, "area")) {
    matches <- sum(columns %in% column)
    label <- sQuote(column, q = FALSE)
    if (matches > 1L) {
      audit_table_error(input$header, label, paste0("duplicate column; keep one ", label, " column"))
    }
    if (matches == 0L && column != "area") {
      detail <- if (column == "se") "add an 'se' or 'moe' column" else "add an 'estimate' column"
      audit_table_error(input$header, label, paste0("required column is missing; ", detail))
    }
  }
  if (!nrow(input$data)) {
    audit_table_error(input$header, "'estimate'", "expected at least one region")
  }
  if ("area" %in% columns) {
    labels <- input$data[[match("area", columns)]]
    if (!is.atomic(labels) || !is.null(dim(labels))) {
      audit_table_error(input$rows[1L], "'area'", "expected one identifier per region")
    }
    areas <- trim_audit_field(as.character(labels))
    invalid <- which(is.na(labels) | !nzchar(areas) | duplicated(areas))[1L]
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], "'area'", "region identifiers must be nonempty and unique")
    }
  }

  estimates <- audit_table_numbers(input$data[[match("estimate", columns)]], input$rows, "'estimate'")
  uncertainty_column <- sQuote(uncertainty, q = FALSE)
  errors <- audit_table_numbers(input$data[[match(uncertainty, columns)]], input$rows,
                                uncertainty_column, nonnegative = TRUE)
  if (uncertainty == "moe") {
    errors <- errors / moe_cutoff(moe_level, "moe_level")
    invalid <- which(!is.finite(errors))[1L]
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], uncertainty_column,
                        "converted standard error is out of numeric range; rescale the input values")
    }
  }
  total <- sum(estimates)
  se <- norm2(errors)
  variance <- se^2
  if (!is.finite(total)) stop("The sum of regional estimates must be finite", call. = FALSE)
  if (se == 0) {
    quantity <- if (uncertainty == "moe") "margin of error" else "standard error"
    audit_table_error(input$rows[1L], uncertainty_column,
                      paste("at least one regional", quantity, "must be positive"))
  }
  if (!is.finite(variance) || variance == 0) {
    stop("The regional total variance is out of numeric range; rescale the estimates and standard errors",
         call. = FALSE)
  }

  # With no shrinkage, the total's local mean and variance are its direct
  # estimate and sampling variance. The standardized design projection is 1.
  local <- structure(list(mean = total, cov = matrix(variance), design_cov = matrix(variance),
                          design_factor = matrix(se), posterior_factor = matrix(se),
                          design_projection = matrix(1)), class = "benchmarkaudit_local")
  audit <- benchmark_audit(local, 1, benchmark_se, 1, radius)
  interval <- robust_interval(local, benchmark, 1, benchmark_se, 1, radius, level)

  cutoff <- central_normal_cutoff(level)
  direct_margin <- cutoff * se
  benchmark_margin <- cutoff * benchmark_se
  direct <- interval_bounds(total, direct_margin)
  benchmark_only <- interval_bounds(benchmark, benchmark_margin)
  comparison <- data.frame(
    lower = c(direct$lower, benchmark_only$lower, interval$lower),
    upper = c(direct$upper, benchmark_only$upper, interval$upper),
    width = 2 * c(direct_margin, benchmark_margin, interval$half_width),
    row.names = c("Direct total", "Benchmark alone", "Adopted")
  )
  # Compare standard errors so endpoint rounding does not affect the reduction.
  result <- structure(list(audit = audit, interval = interval, comparison = comparison,
                           radius = radius, width_reduction = (se - interval$sd) / se),
                      class = "benchmarkaudit_table")

  # The difference has its largest SE at correlation -radius.
  # Scale before squaring, or before subtracting if the raw gap overflowed.
  scale <- max(se, benchmark_se)
  gap <- abs(total - benchmark)
  scaled_gap <- if (is.finite(gap)) gap / scale else abs(total / scale - benchmark / scale)
  direct_se <- se / scale
  reference_se <- benchmark_se / scale
  difference_se <- sqrt(direct_se^2 + reference_se^2 + 2 * radius * direct_se * reference_se)
  if (scaled_gap > 3 * difference_se) attr(result, "totals_disagree") <- TRUE
  result
}

audit_total_choice <- function(weight) {
  if (weight == 0) return("direct")
  if (weight == 1) return("benchmark")
  "weighted"
}

audit_row <- function(x, units = NA_character_) {
  if (!inherits(x, "benchmarkaudit_table")) {
    stop("x must be the result of audit_table()", call. = FALSE)
  }
  if (!is.character(units) || length(units) != 1L ||
      (!is.na(units) && !nzchar(trim_audit_field(units)))) {
    stop("units must be one nonempty string or NA_character_", call. = FALSE)
  }

  comparison <- x$comparison
  data.frame(
    choice = audit_total_choice(x$interval$benchmark_weight),
    radius = x$radius,
    level = x$interval$level,
    units = units,
    direct_lower = comparison$lower[1L],
    direct_upper = comparison$upper[1L],
    direct_width = comparison$width[1L],
    benchmark_lower = comparison$lower[2L],
    benchmark_upper = comparison$upper[2L],
    benchmark_width = comparison$width[2L],
    adopted_lower = comparison$lower[3L],
    adopted_upper = comparison$upper[3L],
    adopted_width = comparison$width[3L],
    width_reduction = x$width_reduction,
    variance_reduction_lower_bound = x$audit$guaranteed_gain
  )
}

print.benchmarkaudit_table <- function(x, ..., details = FALSE) {
  choice <- switch(audit_total_choice(x$interval$benchmark_weight),
                   direct = "the direct total",
                   benchmark = "the benchmark alone",
                   weighted = "a weighted total")
  percent <- function(fraction) {
    if (fraction == 0) "0%" else sprintf("%#.4g%%", 100 * fraction)
  }
  if (isTRUE(attr(x, "totals_disagree", exact = TRUE))) {
    cat("The totals are far apart. Check the period and coverage before choosing a total.\n")
  } else {
    cat("At overlap radius ", format(x$radius, trim = TRUE), ", use ", choice, ".\n", sep = "")
  }
  if (x$width_reduction > 0) {
    cat("The adopted interval is ", percent(x$width_reduction),
        " narrower than the direct interval.\n", sep = "")
  } else {
    cat("The adopted interval has the same width as the direct interval.\n")
  }
  if (x$radius < 1) {
    cat("Check the survey design for evidence supporting this bound (see ?replicate_covariance).\n")
  } else {
    cat("See ?replicate_covariance to assess overlap from matched survey replicates.\n")
  }

  cat("\n", format(100 * x$interval$level, trim = TRUE),
      "% confidence intervals in input units\n", sep = "")
  print(x$comparison, ...)
  cat("\nWith known covariance, the lower bound on variance reduction is ",
      percent(x$audit$guaranteed_gain), " of the direct variance.\n", sep = "")

  if (details) {
    status <- if (x$audit$zero_gain_radius <= x$radius) "possible" else "unattainable"
    cat("\nZero gain is ", status, " at this radius.\n", sep = "")
    cat("The zero_gain_feasible flag applies over the full 0-1 range.\n\n")
    print(x[c("audit", "interval")], ...)
  }
  invisible(x)
}
