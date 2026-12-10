audit_table_error <- function(location, column, detail) {
  stop(location, ", column ", column, ": ", detail, call. = FALSE)
}

read_audit_csv <- function(path) {
  if (!file.exists(path) || dir.exists(path) || file.access(path, 4) != 0L) {
    stop("Cannot read regional CSV: ", path, call. = FALSE)
  }
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  invalid <- which(!validUTF8(lines))[1L]
  if (!is.na(invalid)) {
    audit_table_error(paste("line", invalid), 1L, "expected UTF-8 text")
  }
  if (length(lines)) lines[1L] <- sub("^\ufeff", "", lines[1L])
  line_numbers <- which(nzchar(trimws(lines)))
  if (!length(line_numbers)) {
    audit_table_error("line 1", 1L, "expected a CSV header with estimate and se columns")
  }

  # Consume fields in order and append a delimiter so a final empty field
  # is handled like any other. Quoted fields must end at the delimiter.
  records <- paste0(lines[line_numbers], ",")
  pattern <- '\\G(?:[ \t]*"(?:[^"]|"")*"[ \t]*|[^",]*),'
  fields <- regmatches(records, gregexpr(pattern, records, perl = TRUE))
  matched <- vapply(fields, function(record) sum(nchar(record)), numeric(1))
  malformed <- which(matched != nchar(records))[1L]
  if (!is.na(malformed)) {
    audit_table_error(paste("line", line_numbers[malformed]),
                      length(fields[[malformed]]) + 1L,
                      "invalid CSV quoting; each record must fit on one line")
  }
  decode <- function(record) {
    values <- trimws(sub(",$", "", record))
    gsub('""', '"', sub('^"(.*)"$', '\\1', values), fixed = TRUE)
  }
  header <- decode(fields[[1L]])
  width <- lengths(fields)
  mismatch <- which(width != length(header))[1L]
  if (!is.na(mismatch)) {
    location <- paste("line", line_numbers[mismatch])
    if (width[mismatch] < length(header)) {
      column <- tolower(trimws(header[width[mismatch] + 1L]))
      audit_table_error(location, sQuote(column, q = FALSE), "field is missing")
    }
    audit_table_error(location, length(header) + 1L,
                      "unexpected field; quote values containing commas")
  }
  if (length(fields) == 1L) {
    audit_table_error(paste("line", line_numbers[1L]), "'estimate'", "expected at least one region")
  }
  data <- as.data.frame(do.call(rbind, lapply(fields[-1L], decode)))
  names(data) <- header
  list(data = data, header = paste("line", line_numbers[1L]),
       rows = paste("line", line_numbers[-1L]))
}

audit_table_numbers <- function(values, rows, column, nonnegative = FALSE) {
  if (is.factor(values)) values <- as.character(values)
  if (is.character(values) && is.null(dim(values))) {
    values <- trimws(values)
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
    detail <- if (nonnegative) "expected a finite, nonnegative number" else "expected a finite number"
    audit_table_error(rows[which(invalid)[1L]], column, detail)
  }
  values
}

audit_table <- function(regions, benchmark, benchmark_se, radius, level = 0.95) {
  if (is.character(regions) && length(regions) == 1L && !is.na(regions)) {
    input <- read_audit_csv(regions)
  } else if (is.data.frame(regions)) {
    input <- list(data = regions, header = "header", rows = paste("row", seq_len(nrow(regions))))
  } else {
    stop("regions must be a data frame or a CSV path", call. = FALSE)
  }

  columns <- tolower(trimws(sub("^\ufeff", "", names(input$data))))
  for (column in c("estimate", "se", "area")) {
    matches <- sum(columns %in% column)
    label <- sQuote(column, q = FALSE)
    if (matches > 1L) audit_table_error(input$header, label, "duplicate column")
    if (matches == 0L && column != "area") {
      audit_table_error(input$header, label, "required column is missing")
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
    areas <- trimws(as.character(labels))
    invalid <- which(is.na(labels) | !nzchar(areas) | duplicated(areas))[1L]
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], "'area'", "region identifiers must be nonempty and unique")
    }
  }

  estimates <- audit_table_numbers(input$data[[match("estimate", columns)]], input$rows, "'estimate'")
  errors <- audit_table_numbers(input$data[[match("se", columns)]], input$rows, "'se'", nonnegative = TRUE)
  total <- sum(estimates)
  se <- norm2(errors)
  variance <- se^2
  if (!is.finite(total)) stop("The sum of regional estimates must be finite", call. = FALSE)
  if (se == 0) {
    audit_table_error(input$rows[1L], "'se'", "at least one regional standard error must be positive")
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
  list(audit = benchmark_audit(local, 1, benchmark_se, 1, radius),
       interval = robust_interval(local, benchmark, 1, benchmark_se, 1, radius, level))
}
