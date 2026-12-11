audit_table_error <- function(location, column, detail) {
  stop(location, ", column ", column, ": ", detail, call. = FALSE)
}

trim_audit_field <- function(values) {
  trimws(values, whitespace = "[\\h\\v]")
}

ascii_tolower <- function(values) chartr("A-Z", "a-z", values)
ascii_toupper <- function(values) chartr("a-z", "A-Z", values)

audit_csv_fields <- function(records, separator = ",", extra_separator = "") {
  separators <- paste0(separator, extra_separator)
  pattern <- paste0('\\G(?:\\h*"(?:[^"]|"")*"\\h*|[^"', separators, ']*)', separator)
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

read_audit_csv <- function(path, required_columns = NULL, raw_values = FALSE, allow_empty = FALSE,
                           separator = ",", label = if (is.null(required_columns)) "regional" else "monthly") {
  if (!file.exists(path) || dir.exists(path) || file.access(path, 4) != 0L) {
    stop("Cannot read ", label, " CSV: ", path, call. = FALSE)
  }
  expected <- if (is.null(required_columns)) "estimate and either se or moe" else {
    paste(required_columns, collapse = ", ")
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
    # An ASCII marker survives iconv substitution in non-UTF-8 locales.
    marker <- "\001"
    record <- gsub(marker, "", lines[invalid], fixed = TRUE, useBytes = TRUE)
    record <- iconv(record, from = "UTF-8", to = "UTF-8", sub = marker)
    fields <- audit_csv_fields(paste0(record, separator), separator)[[1L]]
    column <- match(TRUE, grepl(marker, fields, fixed = TRUE), nomatch = length(fields) + 1L)
    audit_table_error(csv_line(invalid), column, "invalid UTF-8; re-export the CSV as UTF-8")
  }
  if (!is.na(nul)) {
    column <- length(audit_csv_fields(lines[nul], separator)[[1L]]) + 1L
    audit_table_error(csv_line(nul), column, "embedded NUL; re-export the CSV as UTF-8")
  }
  if (length(lines)) lines[1L] <- sub("^\ufeff", "", lines[1L])
  line_numbers <- which(nzchar(trim_audit_field(lines)))
  if (!length(line_numbers)) {
    audit_table_error(csv_line(1L), 1L, paste("add a CSV header with", expected))
  }
  header_line <- line_numbers[1L]
  if (separator == "," && grepl(";", lines[header_line], fixed = TRUE)) {
    record <- paste0(lines[header_line], ";")
    # Unquoted commas identify a regular CSV header even if it contains a semicolon.
    fields <- audit_csv_fields(record, separator = ";", extra_separator = ",")[[1L]]
    if (length(fields) > 1L && sum(nchar(fields)) == nchar(record)) {
      detail <- paste("the header uses semicolons as separators.",
                      "Re-export as a comma-separated CSV and use a decimal point for fractions.")
      if (is.null(required_columns)) {
        detail <- paste(detail, "For semicolon-separated files with decimal commas, use csv2 = TRUE.")
      }
      audit_table_error(csv_line(header_line), 1L, detail)
    }
  }

  # Consume fields in order and append a delimiter so a final empty field
  # is handled like any other. Quoted fields must end at the delimiter.
  records <- paste0(lines[line_numbers], separator)
  fields <- audit_csv_fields(records, separator)
  matched <- vapply(fields, function(record) sum(nchar(record)), numeric(1))
  malformed <- which(matched != nchar(records))[1L]
  if (!is.na(malformed)) {
    audit_table_error(csv_line(line_numbers[malformed]),
                      length(fields[[malformed]]) + 1L,
                      paste("invalid CSV quoting; close quoted fields on the same line",
                            "and double quotes inside a quoted field"))
  }
  final_separator <- paste0(separator, "$")
  trim_tokens <- function(record) trim_audit_field(sub(final_separator, "", record))
  decode <- function(values) gsub('""', '"', sub('^"(.*)"$', '\\1', values), fixed = TRUE)
  header <- decode(trim_tokens(fields[[1L]]))
  width <- lengths(fields)
  mismatch <- which(width != length(header))[1L]
  if (!is.na(mismatch)) {
    if (length(header) == 1L) {
      audit_table_error(csv_line(line_numbers[1L]), 1L,
                        paste0("expected a CSV header with ", expected, "; ",
                               "remove any report text above the header"))
    }
    location <- csv_line(line_numbers[mismatch])
    if (width[mismatch] < length(header)) {
      column <- ascii_tolower(trim_audit_field(header[width[mismatch] + 1L]))
      audit_table_error(location, sQuote(column, q = FALSE),
                        "field is missing; supply one field per header column")
    }
    label <- if (separator == ",") "commas" else "semicolons"
    audit_table_error(location, length(header) + 1L,
                      paste("unexpected field; quote values containing", label))
  }
  if (length(fields) == 1L && !allow_empty) {
    if (!is.null(required_columns)) {
      audit_table_error(csv_line(line_numbers[1L]), 1L, "add at least one data row below the CSV header")
    }
    audit_table_error(csv_line(line_numbers[1L]), "'estimate'", "expected at least one region")
  }
  tokens <- as.character(unlist(fields[-1L], use.names = FALSE))
  if (raw_values) {
    values <- sub(final_separator, "", tokens)
    quoted <- grepl('^\\h*"', values, perl = TRUE)
    values[quoted] <- decode(trim_audit_field(values[quoted]))
  } else {
    values <- trim_tokens(tokens)
    values[values == "NA"] <- NA_character_
    values <- decode(values)
  }
  data <- as.data.frame(matrix(values, ncol = length(header), byrow = TRUE))
  names(data) <- header
  list(data = data, header = csv_line(line_numbers[1L]), rows = csv_line(line_numbers[-1L]))
}

audit_table_numbers <- function(values, rows, column, nonnegative = FALSE,
                                range_hint = "rescale the input values", decimal_comma = FALSE,
                                allow_grouping = TRUE) {
  if (is.factor(values)) values <- as.character(values)
  text <- is.character(values) && is.null(dim(values))
  if (text) values <- trim_audit_field(values)
  original <- values
  if (text) {
    mantissa <- if (decimal_comma) {
      "[0-9]+(?:,[0-9]*)?|,[0-9]+"
    } else {
      whole <- if (allow_grouping) "(?:[0-9]+|[1-9][0-9]{0,2}(?:,[0-9]{3})+)" else "[0-9]+"
      paste0(whole, "(?:\\.[0-9]*)?|\\.[0-9]+")
    }
    pattern <- paste0("^[+-]?(?:", mantissa, ")(?:[eE][+-]?[0-9]+)?$")
    well_formed <- grepl(pattern, values, perl = TRUE)
    values[!well_formed] <- NA_character_
    normalized <- if (decimal_comma) chartr(",", ".", values) else gsub(",", "", values, fixed = TRUE)
    values <- suppressWarnings(as.numeric(normalized))
    rounded_to_zero <- which(values == 0)
    out_of_range <- is.infinite(values)
    out_of_range[rounded_to_zero] <- grepl("[1-9]", sub("[eE].*$", "", original[rounded_to_zero]))
    values[out_of_range] <- NA_real_
  }
  if (!is.numeric(values) || is.complex(values) || !is.null(dim(values))) {
    values <- rep(NA_real_, length(rows))
  }
  invalid <- !is.finite(values)
  if (nonnegative) invalid <- invalid | values < 0
  if (any(invalid)) {
    row <- which(invalid)[1L]
    detail <- if (nonnegative) "enter a finite, nonnegative number" else "enter a finite number"
    if (text && out_of_range[row]) {
      detail <- paste("number is out of numeric range;", range_hint)
    } else if (text && !decimal_comma && allow_grouping && !well_formed[row] &&
               grepl(",", original[row], fixed = TRUE)) {
      value <- original[row]
      example <- if (grepl("^[+-]?[0-9]+,[0-9]+(?:[eE][+-]?[0-9]+)?$", value, perl = TRUE)) {
        sub(",", ".", value, fixed = TRUE)
      } else {
        "0.125"
      }
      detail <- paste0("invalid comma grouping in ", encodeString(value, quote = "'"),
                       ". Use groups of three, as in 1,250, with no leading zero in the first group.",
                       " For fractions, use a decimal point, for example ", example, ".")
    } else if (is.atomic(original) && is.null(dim(original)) &&
        (is.na(original[row]) || (text && ascii_toupper(original[row]) %in% c("", "NA", "N/A")))) {
      detail <- paste0("value is missing; ", detail)
    } else if (text && !well_formed[row] && (decimal_comma || !allow_grouping)) {
      mark <- if (decimal_comma) "comma" else "point"
      detail <- paste0(detail, "; use a decimal ", mark, " for fractions and omit thousands separators")
    } else if (text && !well_formed[row]) {
      detail <- paste0(detail, "; remove spaces within numbers and use a decimal point ",
                       "and a plain hyphen (-) for negative values")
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

regional_columns <- function(input, headers, data_frame, include_area = TRUE) {
  columns <- ascii_tolower(gsub("\\h+", " ", headers, perl = TRUE))
  if (data_frame) {
    # read.csv() can append a numeric suffix to a duplicate name.
    bases <- sub("\\.[1-9][0-9]*$", "", headers)
    base_position <- match(bases, headers, nomatch = length(headers) + 1L)
    repaired <- headers != bases & base_position < seq_along(headers)
    columns[repaired] <- columns[base_position[repaired]]
  }
  references <- function(matches) paste0(sQuote(headers[matches], q = FALSE), " (", matches, ")")
  aliases <- function(labels) {
    spellings <- c(labels, chartr(" ", "_", labels), chartr(" ", "-", labels), make.names(labels))
    which(columns %in% spellings)
  }
  single <- function(matches, field) {
    if (length(matches) > 1L) {
      labels <- paste(references(matches), collapse = " and ")
      exact <- all(columns[matches] == field)
      column <- if (exact) sQuote(field, q = FALSE) else labels
      detail <- if (exact) paste("duplicate column matches at", labels) else "duplicate column matches"
      audit_table_error(input$header, column,
                        paste0(detail, "; keep one column or rename the others"))
    }
    matches
  }
  preferred <- function(field, labels) {
    matches <- which(columns == field)
    if (!length(matches)) matches <- aliases(labels)
    single(matches, field)
  }

  estimate <- preferred("estimate", "point estimate")
  area <- if (include_area) preferred("area", "region")
  exact <- intersect(c("se", "moe"), columns)
  if (length(exact)) {
    field <- exact[1L]
    uncertainty <- stats::setNames(list(which(columns == field)), field)
  } else {
    lower <- aliases(c("low ci", "lower ci", "ci low", "ci lower", "lower confidence limit",
                       "lower confidence bound"))
    upper <- aliases(c("high ci", "upper ci", "ci high", "ci upper", "upper confidence limit",
                       "upper confidence bound"))
    uncertainty <- Filter(length, list(
      se = aliases(c("standard error", "std error", "std. error")),
      cv = aliases(c("cv", "coefficient of variation")),
      cv_percent = aliases(c("cv %", "cv%", "cv (%)", "cv(%)", "cv percent", "cv pct",
                             "coefficient of variation (%)")),
      rse_percent = aliases(c("rse (%)", "relative standard error (%)")),
      ci = if (length(lower) && length(upper)) c(lower, upper)
    ))
    if (length(uncertainty) > 1L) {
      labels <- paste(references(sort(unlist(uncertainty))), collapse = ", ")
      audit_table_error(input$header, labels,
                        paste("ambiguous uncertainty columns; keep one uncertainty source",
                              "or rename the chosen standard error to 'se' or margin of error to 'moe'"))
    }
    if (!length(uncertainty) && (length(lower) || length(upper))) {
      missing <- if (length(lower)) "'High CI'" else "'Low CI'"
      audit_table_error(input$header, paste(references(c(lower, upper)), collapse = ", "),
                        paste("supply both lower and upper confidence limits; add a", missing, "column"))
    }
  }
  if (!length(estimate) && !length(uncertainty)) {
    audit_table_error(input$header, "'estimate'",
                      paste("required columns are missing; add 'estimate' or 'Point Estimate', and either 'se' or 'moe',",
                            "'Standard error', a CV or RSE (%) column, or both confidence limits"))
  }
  if (!length(estimate)) {
    audit_table_error(input$header, "'estimate'", "required column is missing; add an 'estimate' column")
  }
  if (!length(uncertainty)) {
    audit_table_error(input$header, "'se'",
                      paste("required column is missing; add an 'se', 'moe', or 'Standard error' column,",
                            "a CV or RSE (%) column, or both confidence limits"))
  }

  field <- names(uncertainty)
  selected <- if (field == "ci") {
    c(ci_lower = single(lower, "lower CI"), ci_upper = single(upper, "upper CI"))
  } else {
    stats::setNames(single(uncertainty[[1L]], field), field)
  }
  c(area = area, estimate = estimate, selected)
}

reported_unit <- function(values, decimal_comma = FALSE) {
  if (is.factor(values)) values <- as.character(values)
  if (!is.character(values)) return(0)
  values <- trim_audit_field(values)
  if (decimal_comma) values <- chartr(",", ".", values)
  exponent <- ifelse(grepl("[eE]", values), sub("^.*[eE]", "", values), "0")
  mantissa <- sub("[eE].*$", "", values)
  decimals <- nchar(sub("^[^.]*\\.?", "", mantissa))
  10^(as.numeric(exponent) - decimals)
}

regional_standard_errors <- function(input, selected, labels, estimates, moe_multiplier, ci_level,
                                     decimal_comma) {
  field <- setdiff(names(selected), c("area", "estimate"))[1L]
  numbers <- function(field, nonnegative = FALSE, values = input$data[[selected[[field]]]], ...) {
    audit_table_numbers(values, input$rows, sQuote(labels[[field]], q = FALSE), nonnegative,
                        decimal_comma = decimal_comma, ...)
  }
  if (field == "ci_lower") {
    lower <- numbers("ci_lower")
    upper <- numbers("ci_upper")
    limit_columns <- paste(sQuote(labels[c("ci_lower", "ci_upper")], q = FALSE), collapse = " and ")
    invalid <- which(lower > estimates | upper < estimates)[1L]
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], limit_columns,
                        "confidence limits must bracket the estimate")
    }
    difference <- abs((estimates - lower) - (upper - estimates))
    roundoff <- (2 * .Machine$double.eps) * pmax(abs(lower), abs(estimates), abs(upper))
    check <- which(difference > roundoff)
    if (length(check)) {
      unit <- function(field) reported_unit(input$data[[selected[[field]]]][check], decimal_comma)
      # Each displayed value may differ from its exact value by half a unit.
      # The estimate contributes twice to the difference of the half-widths.
      allowance <- unit("estimate") + unit("ci_lower") / 2 + unit("ci_upper") / 2
      invalid <- check[which(difference[check] > allowance + roundoff[check])[1L]]
      if (!is.na(invalid)) {
        audit_table_error(input$rows[invalid], limit_columns,
                          paste("confidence limits must be symmetric around the estimate;",
                                "supply a standard error instead or export symmetric normal limits"))
      }
    }
    width <- upper - lower
    cutoff <- moe_cutoff(ci_level, "ci_level")
    errors <- width / (2 * cutoff)
    overflow <- !is.finite(width)
    errors[overflow] <- (upper[overflow] / 2 - lower[overflow] / 2) / cutoff
    has_uncertainty <- upper > lower
  } else if (field %in% c("cv", "cv_percent", "rse_percent")) {
    values <- input$data[[selected[[field]]]]
    if (is.factor(values)) values <- as.character(values)
    percentage <- rep(field != "cv", length(estimates))
    if (is.character(values) && is.null(dim(values))) {
      values <- trim_audit_field(values)
      percentage <- percentage | grepl("%$", values)
      values <- sub("%$", "", values)
    }
    cv <- numbers(field, nonnegative = TRUE, values = values,
                  range_hint = "provide standard errors in an 'se' column",
                  allow_grouping = field != "rse_percent")
    invalid <- which(estimates == 0)[1L]
    if (!is.na(invalid)) {
      measure <- if (field == "rse_percent") "an RSE" else "a CV"
      audit_table_error(input$rows[invalid], sQuote(labels[[field]], q = FALSE),
                        paste(measure, "requires a nonzero estimate; supply a standard error instead"))
    }
    errors <- abs(estimates) * (cv / ifelse(percentage, 100, 1))
    # Divide the estimate first when dividing the CV would lose precision.
    tiny <- percentage & cv < 100 * .Machine$double.xmin
    errors[tiny] <- (abs(estimates[tiny]) / 100) * cv[tiny]
    has_uncertainty <- cv > 0
  } else {
    errors <- numbers(field, nonnegative = TRUE)
    has_uncertainty <- errors > 0
    if (field == "moe") errors <- errors / moe_multiplier
  }
  # A true zero can participate in the regional sum. A rounded zero would hide
  # uncertainty when another row still has a positive standard error.
  underflow <- (decimal_comma || field == "rse_percent") & has_uncertainty & errors == 0
  invalid <- which(!is.finite(errors) | underflow)[1L]
  if (!is.na(invalid)) {
    column <- if (field == "ci_lower") limit_columns else sQuote(labels[[field]], q = FALSE)
    audit_table_error(input$rows[invalid], column,
                      "converted standard error is out of numeric range; rescale the input values")
  }
  errors
}

regional_total_fit <- function(total, se) {
  # Without shrinkage, the total keeps its direct sampling variance.
  variance <- matrix(se^2)
  structure(list(mean = total, cov = variance, design_cov = variance,
                 design_factor = matrix(se), posterior_factor = matrix(se),
                 design_projection = matrix(1)), class = "benchmarkaudit_local")
}

read_benchmark_csv <- function(path, moe_multiplier, ci_level, csv2) {
  input <- read_audit_csv(path, allow_empty = TRUE, separator = if (csv2) ";" else ",",
                          label = "benchmark")
  if (nrow(input$data) != 1L) {
    location <- if (nrow(input$data) == 0L) input$header else input$rows[2L]
    audit_table_error(location, "'estimate'", "supply exactly one benchmark row")
  }
  headers <- trim_audit_field(names(input$data))
  selected <- regional_columns(input, headers, data_frame = FALSE, include_area = FALSE)
  labels <- stats::setNames(headers[selected], names(selected))
  estimate <- audit_table_numbers(input$data[[selected[["estimate"]]]], input$rows,
                                   sQuote(labels[["estimate"]], q = FALSE), decimal_comma = csv2)
  se <- regional_standard_errors(input, selected, labels, estimate, moe_multiplier, ci_level, csv2)
  if (se == 0) {
    uncertainty <- paste(sQuote(labels[-1L], q = FALSE), collapse = " and ")
    audit_table_error(input$rows, uncertainty, "the benchmark standard error must be positive")
  }
  list(estimate = estimate, se = se, columns = unname(labels))
}

audit_table <- function(regions, benchmark, benchmark_se, radius = 1, level = 0.95,
                        moe_level = 0.90, ci_level = 0.95, csv2 = FALSE,
                        benchmark_moe_level = moe_level) {
  if (!is.logical(csv2) || length(csv2) != 1L || is.na(csv2)) {
    stop("csv2 must be TRUE or FALSE", call. = FALSE)
  }
  if (is.character(regions) && length(regions) == 1L && !is.na(regions)) {
    input <- read_audit_csv(regions, separator = if (csv2) ";" else ",")
  } else if (is.data.frame(regions)) {
    if (csv2) stop("csv2 = TRUE requires a CSV path", call. = FALSE)
    input <- list(data = regions, header = "header", rows = paste("row", seq_len(nrow(regions))))
  } else {
    stop("regions must be a data frame or a CSV path", call. = FALSE)
  }

  headers <- trim_audit_field(sub("^\ufeff", "", names(input$data)))
  selected <- regional_columns(input, headers, is.data.frame(regions))
  labels <- stats::setNames(headers[selected], names(selected))
  if (all(ascii_tolower(labels) %in% c("area", "estimate", "se", "moe"))) labels[] <- names(selected)
  uncertainty <- names(selected)[!names(selected) %in% c("area", "estimate")][1L]
  uncertainty_column <- sQuote(labels[[uncertainty]], q = FALSE)
  if (!nrow(input$data)) {
    audit_table_error(input$header, "'estimate'", "expected at least one region")
  }
  if ("area" %in% names(selected)) {
    identifiers <- input$data[[selected[["area"]]]]
    area_column <- sQuote(labels[["area"]], q = FALSE)
    if (!is.atomic(identifiers) || !is.null(dim(identifiers))) {
      audit_table_error(input$rows[1L], area_column, "expected one identifier per region")
    }
    areas <- trim_audit_field(as.character(identifiers))
    area_keys <- stringi::stri_trans_nfc(areas)
    missing <- is.na(identifiers) | is.na(areas) | !nzchar(areas)
    invalid <- which(missing | duplicated(area_keys))[1L]
    if (!is.na(invalid)) {
      detail <- "region identifier is missing; enter a nonempty, unique identifier"
      if (!missing[invalid]) {
        first <- match(area_keys[invalid], area_keys)
        detail <- paste0("duplicate region identifier ", sQuote(areas[invalid], q = FALSE),
                         "; use one row per region (first seen at ", input$rows[first], ")")
      }
      audit_table_error(input$rows[invalid], area_column, detail)
    }
  }

  estimates <- audit_table_numbers(input$data[[selected[["estimate"]]]], input$rows,
                                   sQuote(labels[["estimate"]], q = FALSE), decimal_comma = csv2)
  errors <- regional_standard_errors(input, selected, labels, estimates,
                                     moe_cutoff(moe_level, "moe_level"), ci_level, csv2)
  if (any(estimates < 0) && any(estimates > 0)) {
    # Combine large signed estimates before small terms, in a fixed order.
    # Use the same compensated arithmetic as the interval center.
    ordered <- estimates[order(abs(estimates), estimates, decreasing = TRUE, method = "radix")]
    total <- compensated_dot(ordered, rep(1, length(ordered)))
  } else {
    total <- sum(estimates)
  }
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

  reference <- NULL
  if (is.character(benchmark) && length(benchmark) == 1L && !is.na(benchmark)) {
    if (!missing(benchmark_se)) {
      stop("Omit benchmark_se when benchmark is a CSV path", call. = FALSE)
    }
    level_argument <- if (missing(benchmark_moe_level)) "moe_level" else "benchmark_moe_level"
    reference <- read_benchmark_csv(benchmark, moe_cutoff(benchmark_moe_level, level_argument),
                                    ci_level, csv2)
    benchmark <- reference$estimate
    benchmark_se <- reference$se
  }

  local <- regional_total_fit(total, se)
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
  attr(result, "sampling_se") <- c(se, benchmark_se)
  attr(result, "source_centers") <- unname(c(total, benchmark))
  attr(result, "input_columns") <- unname(labels)
  if (!is.null(reference)) attr(result, "benchmark_columns") <- reference$columns
  if (total == benchmark) attr(result, "totals_match") <- TRUE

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

audit_review_fields <- function(x, design) {
  fields <- c("county_calibrated", "county_error_assumption", "county_error_basis", "radius_basis")
  if (!is.list(design) || length(names(design)) != length(design) ||
      anyDuplicated(names(design)) || !all(names(design) %in% fields)) {
    stop("design must be a named list. Use county_calibrated, county_error_assumption, ",
         "county_error_basis and radius_basis.", call. = FALSE)
  }
  field <- function(name, default = "", choices = NULL) {
    value <- design[[name, exact = TRUE]]
    if (is.null(value)) return(default)
    if (!is.character(value) || length(value) != 1L) {
      stop("design$", name, " must be one string.", call. = FALSE)
    }
    value <- trim_audit_field(value)
    if (is.na(value) || !nzchar(value)) return(default)
    if (!is.null(choices)) {
      value <- ascii_tolower(value)
      if (!value %in% choices) {
        stop("design$", name, " must be ", paste(choices, collapse = ", "), ".", call. = FALSE)
      }
    }
    value
  }
  calibrated <- field("county_calibrated", "unknown", c("yes", "no", "unknown"))
  assumption <- field("county_error_assumption", "unknown", c("uncorrelated", "correlated", "unknown"))
  county_basis <- field("county_error_basis")
  radius_basis <- field("radius_basis", if (x$radius == 1) "Full correlation range." else "")

  checks <- c(
    if (isTRUE(attr(x, "totals_disagree", exact = TRUE))) "Check that both totals use the same period and coverage.",
    switch(calibrated,
           yes = "Use the published design variance for calibrated county estimates.",
           unknown = "Check whether county estimates were calibrated to the state total."),
    switch(assumption,
           correlated = "Use the survey design to account for county error covariance.",
           unknown = "Check the county error covariance.",
           uncorrelated = if (!nzchar(county_basis)) "Document support for zero county error covariance."),
    if (!nzchar(radius_basis)) "Document a design basis for the overlap radius."
  )
  data.frame(county_calibrated = calibrated, county_error_model = "Zero county error covariance.",
             county_error_assumption = assumption,
             county_error_basis = county_basis, radius_basis = radius_basis,
             review_status = if (length(checks)) "Review needed" else "No open assumption checks",
             review_checks = paste(checks, collapse = " "))
}

print_audit_review <- function(review) {
  cat(review$review_status, ".", sep = "")
  if (nzchar(review$review_checks)) cat(" ", review$review_checks, sep = "")
  cat("\nCounties calibrated to the state total? ", review$county_calibrated, "\n", sep = "")
  cat("Model assumption. ", review$county_error_model, "\n", sep = "")
  cat("County error assessment. ", review$county_error_assumption, "\n", sep = "")
  cat("County error basis. ", if (nzchar(review$county_error_basis)) review$county_error_basis else "Not supplied.",
      "\n", sep = "")
  cat("Overlap radius basis. ", if (nzchar(review$radius_basis)) review$radius_basis else "Not supplied.",
      "\n", sep = "")
}

audit_row <- function(x, units = NA_character_, design = NULL, centers = FALSE) {
  if (!inherits(x, "benchmarkaudit_table")) {
    stop("x must be the result of audit_table()", call. = FALSE)
  }
  if (!is.character(units) || length(units) != 1L ||
      (!is.na(units) && !nzchar(trim_audit_field(units)))) {
    stop("units must be one nonempty string or NA_character_", call. = FALSE)
  }
  if (!is.logical(centers) || length(centers) != 1L || is.na(centers)) {
    stop("centers must be TRUE or FALSE", call. = FALSE)
  }

  comparison <- x$comparison
  choice <- audit_total_choice(x$interval$benchmark_weight)
  if (isTRUE(attr(x, "totals_disagree", exact = TRUE))) choice <- "review"
  row <- data.frame(
    choice = choice,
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
    variance_reduction_lower_bound = x$audit$guaranteed_gain,
    adopted_center = x$interval$center,
    benchmark_weight = x$interval$benchmark_weight
  )
  if (centers) {
    source_centers <- attr(x, "source_centers", exact = TRUE)
    if (is.null(source_centers)) {
      stop("Run audit_table() again to record the direct and benchmark centers.", call. = FALSE)
    }
    row$direct_center <- source_centers[1L]
    row$benchmark_center <- source_centers[2L]
  }
  if (is.null(design)) return(row)
  cbind(row, audit_review_fields(x, design))
}

print.benchmarkaudit_table <- function(x, ..., details = FALSE, design = NULL) {
  choice <- switch(audit_total_choice(x$interval$benchmark_weight),
                   direct = "the direct total",
                   benchmark = "the benchmark alone",
                   weighted = "a weighted total")
  percent <- function(fraction) {
    if (fraction == 0) "0%" else sprintf("%#.4g%%", 100 * fraction)
  }
  interval_label <- if (is.null(design)) "adopted interval" else "model interval"
  if (!is.null(design)) {
    review <- audit_review_fields(x, design)
    cat("At overlap radius ", format(x$radius, trim = TRUE),
        ", the model selects ", choice, ". ", sep = "")
    print_audit_review(review)
  } else if (isTRUE(attr(x, "totals_disagree", exact = TRUE))) {
    cat("The totals are far apart. Check the period and coverage before choosing a total.\n")
  } else if (isTRUE(attr(x, "totals_match", exact = TRUE))) {
    cat("The regional sum equals the benchmark estimate. Check for prior benchmarking.\n")
    cat("At overlap radius ", format(x$radius, trim = TRUE),
        ", the model selects ", choice, ".\n", sep = "")
  } else {
    cat("At overlap radius ", format(x$radius, trim = TRUE), ", use ", choice, ".\n", sep = "")
  }
  if (x$width_reduction > 0) {
    cat("The ", interval_label, " is ", percent(x$width_reduction),
        " narrower than the direct interval.\n", sep = "")
  } else {
    cat("The ", interval_label, " has the same width as the direct interval.\n", sep = "")
  }
  if (x$radius < 1) {
    cat("Check the survey design for evidence supporting this bound (see ?replicate_covariance).\n")
  } else {
    cat("See ?replicate_covariance to assess overlap from matched survey replicates.\n")
  }

  input_columns <- attr(x, "input_columns", exact = TRUE)
  if (!is.null(input_columns)) {
    cat("Input columns: ", paste(sQuote(input_columns, q = FALSE), collapse = ", "), ".\n", sep = "")
  }
  benchmark_columns <- attr(x, "benchmark_columns", exact = TRUE)
  if (!is.null(benchmark_columns)) {
    cat("Benchmark columns: ", paste(sQuote(benchmark_columns, q = FALSE), collapse = ", "),
        ".\n", sep = "")
  }
  cat("\n", format(100 * x$interval$level, trim = TRUE),
      "% confidence intervals in input units\n", sep = "")
  comparison <- x$comparison
  if (!is.null(design)) row.names(comparison)[3L] <- "Selected by model"
  print(comparison, ...)
  cat("\nWith known covariance, the lower bound on variance reduction is ",
      percent(x$audit$guaranteed_gain), " of the direct variance.\n", sep = "")

  sampling_se <- attr(x, "sampling_se", exact = TRUE)
  if (!is.null(sampling_se)) {
    # Interval widths depend on the sampling errors and level alone.
    local <- regional_total_fit(0, sampling_se[1L])
    radii <- c(0, 0.25, 0.5, 0.75, 1)
    widths <- vapply(radii, function(radius) {
      2 * robust_interval(local, 0, 1, sampling_se[2L], 1, radius, x$interval$level)$half_width
    }, numeric(1L))
    cat("\nModeled interval width by overlap radius (input units)\n")
    print(data.frame(radius = radii, width = widths), row.names = FALSE)
  }

  if (details) {
    status <- if (x$audit$zero_gain_radius <= x$radius) "possible" else "unattainable"
    cat("\nZero gain is ", status, " at this radius.\n", sep = "")
    cat("The zero_gain_feasible flag applies over the full 0-1 range.\n\n")
    print(x[c("audit", "interval")], ...)
  }
  invisible(x)
}
