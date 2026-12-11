month_period <- function(values, rows, column, allow_month = TRUE) {
  normalized <- rep(NA_character_, length(values))
  if (allow_month) {
    monthly <- grepl("^[0-9]{4}-[0-9]{2}$", values)
    month_dates <- as.Date(paste0(values[monthly], "-01"), format = "%Y-%m-%d")
    normalized[monthly] <- format(month_dates, "%Y-%m")
  }

  formats <- c(
    "%Y-%m-%d" = "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
    "%Y/%m/%d" = "^[0-9]{4}/[0-9]{1,2}/[0-9]{1,2}$",
    "%m/%d/%Y" = "^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$"
  )
  for (date_format in names(formats)) {
    matching <- grepl(formats[[date_format]], values)
    normalized[matching] <- format(as.Date(values[matching], format = date_format), "%Y-%m-%d")
  }
  invalid <- match(TRUE, is.na(normalized))
  if (!is.na(invalid)) {
    formats <- paste0(if (allow_month) "YYYY-MM, ", "YYYY-MM-DD, YYYY/MM/DD, or MM/DD/YYYY")
    audit_table_error(rows[invalid], column, paste("enter a valid date as", formats))
  }
  normalized
}

month_note <- function(values) {
  values <- trim_audit_field(values)
  values[is.na(values) | ascii_toupper(values) %in% c("NA", "N/A")] <- ""
  values
}

month_option <- function(values, rows, column, choices) {
  values <- ascii_tolower(month_note(values))
  values[values == ""] <- "unknown"
  invalid <- match(FALSE, values %in% choices)
  if (!is.na(invalid)) {
    audit_table_error(rows[invalid], sQuote(column, q = FALSE),
                      paste0("enter ", choices[1L], ", ", choices[2L], ", or unknown"))
  }
  values
}

month_columns <- function(input, required, aliases = character()) {
  headers <- trim_audit_field(names(input$data))
  columns <- ascii_toupper(headers)
  indices <- vapply(required, function(column) {
    matches <- which(columns == column)
    if (!length(matches)) matches <- which(columns %in% names(aliases)[aliases == column])
    if (!length(matches)) {
      audit_table_error(input$header, sQuote(column, q = FALSE),
                        paste("required column is missing. Please add a", column, "column"))
    }
    if (length(matches) > 1L) {
      audit_table_error(input$header, sQuote(column, q = FALSE),
                        paste("duplicate column. Please keep one", column, "column"))
    }
    matches
  }, integer(1))
  data <- input$data[indices]
  names(data) <- required
  labels <- required
  used_alias <- ascii_toupper(headers[indices]) != required
  labels[used_alias] <- headers[indices[used_alias]]
  list(data = data, labels = stats::setNames(labels, required))
}

month_key_aliases <- c(RELEASE_MONTH = "PERIOD", "RELEASE PERIOD" = "PERIOD",
                       STATE_FIPS = "STATEFP", "STATE FIPS" = "STATEFP",
                       MEASURE = "INDICATOR", POPULATION = "UNIVERSE")
month_group_columns <- c("PERIOD", "STATEFP", "INDICATOR", "UNIVERSE")

month_keys <- function(keys, rows, labels) {
  for (column in names(keys)) {
    values <- stringi::stri_trans_nfc(trim_audit_field(keys[[column]]))
    missing <- match(TRUE, is.na(values) | !nzchar(values))
    if (!is.na(missing)) {
      audit_table_error(rows[missing], sQuote(labels[[column]], q = FALSE),
                        paste("enter the original", labels[[column]], "key"))
    }
    keys[[column]] <- values
  }
  keys$PERIOD <- month_period(keys$PERIOD, rows, sQuote(labels[["PERIOD"]], q = FALSE))
  keys
}

month_group_key <- function(keys) {
  if (!nrow(keys)) return(character())
  do.call(paste, c(unname(keys[month_group_columns]), sep = "\r"))
}

month_group_label <- function(labels) {
  sQuote(paste(labels[month_group_columns], collapse = ", "), q = FALSE)
}

read_month_table <- function(path, state = FALSE) {
  key_columns <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  required <- c(key_columns, "ESTIMATE_N", "MOE90_N")
  if (state) {
    required <- c(required, "COUNTY_CALIBRATED", "COUNTY_ERROR_ASSUMPTION",
                  "COUNTY_ERROR_BASIS", "RADIUS", "RADIUS_BASIS")
  }
  aliases <- c(month_key_aliases, COUNT_PEOPLE = "ESTIMATE_N", MARGIN90_PEOPLE = "MOE90_N",
               stats::setNames("GEOID", if (state) "STATE_GEOID" else "COUNTY_FIPS"))
  input <- read_audit_csv(path, required_columns = required, raw_values = TRUE)
  table <- month_columns(input, required, aliases)
  data <- table$data
  labels <- table$labels
  keys <- month_keys(data[key_columns], input$rows, labels)
  key <- month_group_key(keys)
  unique_key <- if (state) key else paste(key, keys$GEOID, sep = "\r")
  duplicate <- anyDuplicated(unique_key)
  if (duplicate) {
    first <- match(unique_key[duplicate], unique_key)
    column <- if (state) month_group_label(labels) else sQuote(labels[["GEOID"]], q = FALSE)
    detail <- if (state) "duplicate state group. Keep one state row per group." else
      "duplicate county key. Keep one row per county in the group."
    audit_table_error(input$rows[duplicate], column,
                      paste(detail, "First seen at", input$rows[first]))
  }
  for (column in c("ESTIMATE_N", "MOE90_N")) {
    data[[column]] <- audit_table_numbers(data[[column]], input$rows,
                                          sQuote(labels[[column]], q = FALSE), nonnegative = TRUE)
  }
  margin_column <- sQuote(labels[["MOE90_N"]], q = FALSE)
  if (state) {
    bad_margin <- match(TRUE, data$MOE90_N == 0)
    if (!is.na(bad_margin)) {
      audit_table_error(input$rows[bad_margin], margin_column, "enter a positive state margin of error")
    }
    data$COUNTY_CALIBRATED <- month_option(data$COUNTY_CALIBRATED, input$rows, labels[["COUNTY_CALIBRATED"]],
                                           c("yes", "no", "unknown"))
    data$COUNTY_ERROR_ASSUMPTION <- month_option(data$COUNTY_ERROR_ASSUMPTION, input$rows,
                                                 labels[["COUNTY_ERROR_ASSUMPTION"]],
                                                 c("uncorrelated", "correlated", "unknown"))
    data$COUNTY_ERROR_BASIS <- month_note(data$COUNTY_ERROR_BASIS)
    data$RADIUS_BASIS <- month_note(data$RADIUS_BASIS)
    radius_column <- sQuote(labels[["RADIUS"]], q = FALSE)
    data$RADIUS <- audit_table_numbers(data$RADIUS, input$rows, radius_column)
    invalid <- match(TRUE, data$RADIUS < 0 | data$RADIUS > 1)
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], radius_column, "enter a number from 0 to 1")
    }
  } else {
    bad_margin <- match(FALSE, key %in% key[data$MOE90_N > 0])
    if (!is.na(bad_margin)) {
      audit_table_error(input$rows[bad_margin], margin_column,
                        "enter at least one positive county margin of error in the group")
    }
  }
  list(data = data, rows = input$rows, key = key, labels = labels)
}

read_month_inputs <- function(counties, states) {
  county <- read_month_table(counties)
  state <- read_month_table(states, state = TRUE)
  missing_state <- match(FALSE, county$key %in% state$key)
  if (!is.na(missing_state)) {
    audit_table_error(county$rows[missing_state], month_group_label(county$labels),
                      paste("no matching state group. Please add a state row with these keys to", states))
  }
  missing_counties <- match(FALSE, state$key %in% county$key)
  if (!is.na(missing_counties)) {
    audit_table_error(state$rows[missing_counties], month_group_label(state$labels),
                      paste("no matching counties. Please add county rows with these keys to", counties))
  }
  list(county = county, state = state)
}
