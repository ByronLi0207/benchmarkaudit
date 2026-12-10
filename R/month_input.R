month_period <- function(values, rows) {
  normalized <- rep(NA_character_, length(values))
  monthly <- grepl("^[0-9]{4}-[0-9]{2}$", values)
  month_dates <- as.Date(paste0(values[monthly], "-01"), format = "%Y-%m-%d")
  normalized[monthly] <- format(month_dates, "%Y-%m")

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
    audit_table_error(rows[invalid], "'PERIOD'",
                      "enter a valid date as YYYY-MM, YYYY-MM-DD, YYYY/MM/DD, or MM/DD/YYYY")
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

read_month_table <- function(path, state = FALSE) {
  group_columns <- c("PERIOD", "STATEFP", "INDICATOR", "UNIVERSE")
  key_columns <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  required <- c(key_columns, "ESTIMATE_N", "MOE90_N")
  if (state) {
    required <- c(required, "COUNTY_CALIBRATED", "COUNTY_ERROR_ASSUMPTION",
                  "COUNTY_ERROR_BASIS", "RADIUS", "RADIUS_BASIS")
  }
  input <- read_audit_csv(path, required_columns = required, raw_values = TRUE)
  columns <- ascii_toupper(trim_audit_field(names(input$data)))
  for (column in required) {
    count <- sum(columns == column)
    if (count == 0L) {
      audit_table_error(input$header, sQuote(column, q = FALSE),
                        paste("required column is missing. Please add a", column, "column"))
    }
    if (count > 1L) {
      audit_table_error(input$header, sQuote(column, q = FALSE),
                        paste("duplicate column. Please keep one", column, "column"))
    }
  }
  data <- input$data[match(required, columns)]
  names(data) <- required
  keys <- data[key_columns]
  for (column in key_columns) {
    values <- stringi::stri_trans_nfc(trim_audit_field(keys[[column]]))
    missing <- match(TRUE, is.na(values) | !nzchar(values))
    if (!is.na(missing)) {
      audit_table_error(input$rows[missing], sQuote(column, q = FALSE),
                        paste("enter the original", column, "key"))
    }
    keys[[column]] <- values
  }
  keys$PERIOD <- month_period(keys$PERIOD, input$rows)
  key <- do.call(paste, c(unname(keys[group_columns]), sep = "\r"))
  unique_key <- if (state) key else paste(key, keys$GEOID, sep = "\r")
  duplicate <- anyDuplicated(unique_key)
  if (duplicate) {
    first <- match(unique_key[duplicate], unique_key)
    column <- if (state) "'PERIOD, STATEFP, INDICATOR, UNIVERSE'" else "'GEOID'"
    detail <- if (state) "duplicate state group. Keep one state row per group." else
      "duplicate county key. Keep one row per county in the group."
    audit_table_error(input$rows[duplicate], column,
                      paste(detail, "First seen at", input$rows[first]))
  }
  for (column in c("ESTIMATE_N", "MOE90_N")) {
    data[[column]] <- audit_table_numbers(data[[column]], input$rows, sQuote(column, q = FALSE),
                                          nonnegative = TRUE)
  }
  if (state) {
    bad_margin <- match(TRUE, data$MOE90_N == 0)
    if (!is.na(bad_margin)) {
      audit_table_error(input$rows[bad_margin], "'MOE90_N'", "enter a positive state margin of error")
    }
    data$COUNTY_CALIBRATED <- month_option(data$COUNTY_CALIBRATED, input$rows, "COUNTY_CALIBRATED",
                                           c("yes", "no", "unknown"))
    data$COUNTY_ERROR_ASSUMPTION <- month_option(data$COUNTY_ERROR_ASSUMPTION, input$rows,
                                                 "COUNTY_ERROR_ASSUMPTION",
                                                 c("uncorrelated", "correlated", "unknown"))
    data$COUNTY_ERROR_BASIS <- month_note(data$COUNTY_ERROR_BASIS)
    data$RADIUS_BASIS <- month_note(data$RADIUS_BASIS)
    data$RADIUS <- audit_table_numbers(data$RADIUS, input$rows, "'RADIUS'")
    invalid <- match(TRUE, data$RADIUS < 0 | data$RADIUS > 1)
    if (!is.na(invalid)) {
      audit_table_error(input$rows[invalid], "'RADIUS'", "enter a number from 0 to 1")
    }
  } else {
    bad_margin <- match(FALSE, key %in% key[data$MOE90_N > 0])
    if (!is.na(bad_margin)) {
      audit_table_error(input$rows[bad_margin], "'MOE90_N'",
                        "enter at least one positive county margin of error in the group")
    }
  }
  list(data = data, rows = input$rows, key = key)
}

read_month_inputs <- function(counties, states) {
  county <- read_month_table(counties)
  state <- read_month_table(states, state = TRUE)
  group_columns <- "'PERIOD, STATEFP, INDICATOR, UNIVERSE'"
  missing_state <- match(FALSE, county$key %in% state$key)
  if (!is.na(missing_state)) {
    audit_table_error(county$rows[missing_state], group_columns,
                      paste("no matching state group. Please add a state row with these keys to", states))
  }
  missing_counties <- match(FALSE, state$key %in% county$key)
  if (!is.na(missing_counties)) {
    audit_table_error(state$rows[missing_counties], group_columns,
                      paste("no matching counties. Please add county rows with these keys to", counties))
  }
  list(county = county, state = state)
}
