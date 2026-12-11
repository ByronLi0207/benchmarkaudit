month_replicate_columns <- paste0("VAR_REP", seq_len(80L))
month_replicate_scale <- 4 / length(month_replicate_columns)
month_replicate_multiplier <- 1.645
month_replicate_adoption <- "Use published state estimate. Combining adds no precision."

read_month_replicate_table <- function(path, state = FALSE) {
  keys <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  numbers <- c("ESTIMATE_N", "MOE90_N", month_replicate_columns)
  aliases <- c(month_key_aliases, ESTIMATE = "ESTIMATE_N", MOE = "MOE90_N",
               COUNT_PEOPLE = "ESTIMATE_N", MARGIN90_PEOPLE = "MOE90_N",
               stats::setNames("GEOID", if (state) "STATE_GEOID" else "COUNTY_FIPS"))
  input <- read_audit_csv(path, required_columns = c(keys, "ESTIMATE or ESTIMATE_N",
                          "MOE or MOE90_N", "Var_Rep1 through Var_Rep80"), raw_values = TRUE)
  table <- month_columns(input, c(keys, numbers), aliases)
  data <- table$data
  labels <- table$labels
  normalized_keys <- month_keys(data[keys], input$rows, labels)
  if (!state) {
    # Older ACS GEOIDs omit the two-digit geographic variant.
    county_fips <- sub("^050([0-9]{2})?[0-9]{2}US", "", normalized_keys$GEOID)
    county_state <- substr(county_fips, 1L, 2L)
    mismatch <- match(TRUE, grepl("^[0-9]{5}$", county_fips) & county_state != normalized_keys$STATEFP)
    if (!is.na(mismatch)) {
      state_code <- normalized_keys$STATEFP[mismatch]
      if (paste0("0", state_code) == county_state[mismatch]) {
        audit_table_error(input$rows[mismatch], sQuote(labels[["STATEFP"]], q = FALSE),
                          paste0("STATEFP must be two digits, e.g. ", county_state[mismatch],
                                 ". Import the column as Text in Excel to keep the leading zero."))
      }
      audit_table_error(input$rows[mismatch], sQuote(labels[["GEOID"]], q = FALSE),
                        paste0("county state code ", county_state[mismatch], " does not match ",
                               labels[["STATEFP"]], " ", state_code,
                               ". Enter the original county GEOID and its matching two-digit state FIPS code."))
    }
  }
  key <- month_group_key(normalized_keys)
  unique_key <- if (state) key else paste(key, normalized_keys$GEOID, sep = "\r")
  duplicate <- anyDuplicated(unique_key)
  if (duplicate) {
    column <- if (state) month_group_label(labels) else sQuote(labels[["GEOID"]], q = FALSE)
    detail <- if (state) "duplicate state group. Keep one state row per group." else
      "duplicate county key. Keep one row per county in the group."
    first <- match(unique_key[duplicate], unique_key)
    audit_table_error(input$rows[duplicate], column, paste(detail, "First seen at", input$rows[first]))
  }
  for (column in numbers) {
    data[[column]] <- audit_table_numbers(data[[column]], input$rows,
                                          sQuote(labels[[column]], q = FALSE), nonnegative = TRUE)
  }
  list(data = data, rows = input$rows, key = key, labels = labels)
}

read_month_replicates <- function(counties, states) {
  county <- read_month_replicate_table(counties)
  state <- read_month_replicate_table(states, state = TRUE)
  missing_state <- match(FALSE, county$key %in% state$key)
  if (!is.na(missing_state)) {
    audit_table_error(county$rows[missing_state], month_group_label(county$labels),
                      paste("no matching state group. Add a state row with these keys to", states))
  }
  missing_counties <- match(FALSE, state$key %in% county$key)
  if (!is.na(missing_counties)) {
    audit_table_error(state$rows[missing_counties], month_group_label(state$labels),
                      paste("no matching counties. Add county rows with these keys to", counties))
  }
  list(county = county, state = state)
}

month_replicate_report <- function(input) {
  county <- input$county
  state <- input$state
  groups <- split(seq_along(county$key), match(county$key, state$key))
  keys <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  rows <- lapply(seq_len(nrow(state$data)), function(i) {
    county_indices <- groups[[as.character(i)]]
    columns <- c("ESTIMATE_N", month_replicate_columns)
    county_values <- colSums(as.matrix(county$data[county_indices, columns, drop = FALSE]))
    invalid <- match(FALSE, is.finite(county_values))
    if (!is.na(invalid)) {
      audit_table_error(county$rows[county_indices[1L]], sQuote(county$labels[[columns[invalid]]], q = FALSE),
                        "county sum is out of range. Check the counts in this group.")
    }
    state_values <- unlist(state$data[i, columns], use.names = FALSE)
    county_estimate <- county_values[[1L]]
    state_estimate <- state_values[[1L]]
    county_replicates <- county_values[-1L]
    state_replicates <- state_values[-1L]
    deviations <- rbind(county_replicates - county_estimate, state_replicates - state_estimate)
    covariance <- tryCatch(replicate_covariance(deviations, month_replicate_scale), error = function(error) {
      audit_table_error(state$rows[i], "'Var_Rep1 through Var_Rep80'", conditionMessage(error))
    })
    margins <- month_replicate_multiplier * sqrt(diag(covariance))
    estimate_gap <- abs(county_estimate - state_estimate)
    replicate_gap <- max(abs(county_replicates - state_replicates))
    published_margin <- state$data$MOE90_N[i]
    margin_roundoff <- 2 * .Machine$double.eps * max(published_margin, margins[2L])
    finding <- if (county_estimate == 0 || state_estimate == 0) {
      "Check the survey guidance for zero estimates."
    } else if (any(margins == 0) || published_margin == 0) {
      "Check the zero margin of error."
    } else if (abs(published_margin - margins[2L]) > 0.5 + margin_roundoff) {
      "Check the published state margin against the state replicates."
    } else if (estimate_gap != 0 || replicate_gap != 0) {
      "Check differences before choosing a source."
    } else {
      month_replicate_adoption
    }
    cbind(state$data[i, keys, drop = FALSE], data.frame(
      "County sum" = county_estimate,
      "State estimate" = state_estimate,
      "County design margin" = margins[1L],
      "State design margin" = margins[2L],
      "Published state margin" = published_margin,
      "Estimate gap" = estimate_gap,
      "Largest replicate gap" = replicate_gap,
      "Design finding" = finding,
      check.names = FALSE
    ))
  })
  do.call(rbind, rows)
}
