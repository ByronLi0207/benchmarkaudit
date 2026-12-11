check_month_review <- function(path, report, current_key, rounded_numbers = NULL) {
  # The monthly CSV omits columns that have no values in any group.
  present <- vapply(report, function(values) any(!is.na(values) & nzchar(values)), logical(1))
  fields <- names(report)[present]
  required <- ascii_toupper(fields)
  input <- read_audit_csv(path, required_columns = required, raw_values = TRUE)
  table <- month_columns(input, required)
  names(table$data) <- names(table$labels) <- fields
  keys <- month_keys(table$data[month_group_columns], input$rows, table$labels)
  key <- month_group_key(keys)
  group_column <- month_group_label(table$labels)
  duplicate <- anyDuplicated(key)
  if (duplicate) {
    audit_table_error(input$rows[duplicate], group_column,
                      "keep one review row per group. Run the monthly review again.")
  }
  original <- match(key, current_key)
  extra <- match(TRUE, is.na(original))
  if (!is.na(extra)) {
    audit_table_error(input$rows[extra], group_column,
                      "no matching group in the current inputs. Run the monthly review again.")
  }
  missing <- match(FALSE, current_key %in% key)
  if (!is.na(missing)) {
    group <- paste(unlist(report[missing, month_group_columns]), collapse = " / ")
    audit_table_error(input$header, group_column,
                      paste0("review is missing ", group, ". Run the monthly review again."))
  }

  for (column in setdiff(fields, month_group_columns)) {
    supplied <- table$data[[column]]
    expected <- report[[column]][original]
    label <- sQuote(column, q = FALSE)
    if (is.numeric(expected)) {
      supplied <- audit_table_numbers(supplied, input$rows, label)
      # Accept older full-precision CSV values as well as rounded replicate gaps.
      differs <- function(value) abs(supplied - value) > 1e-12 * abs(value)
      different <- differs(expected)
      rounded <- rounded_numbers[[column]]
      if (!is.null(rounded)) different <- different & differs(rounded[original])
    } else {
      different <- stringi::stri_trans_nfc(trim_audit_field(supplied)) !=
        stringi::stri_trans_nfc(trim_audit_field(expected))
    }
    stale <- match(TRUE, different)
    if (!is.na(stale)) {
      audit_table_error(input$rows[stale], label,
                        "review differs from the current inputs. Run the monthly review again.")
    }
  }
}

month_choice_fields <- c("source", "Evidence", "Reviewer", "Confirmed on", "Input version")
month_input_stamp_column <- "Reviewed inputs (MD5)"

month_input_md5 <- function(paths) {
  checksums <- unname(tools::md5sum(path.expand(paths)))
  unreadable <- match(TRUE, is.na(checksums))
  if (!is.na(unreadable)) {
    stop("Cannot read ", paths[unreadable], ". Choose a readable input CSV file.", call. = FALSE)
  }
  checksums
}

month_input_stamp <- function(checksums) paste(checksums, collapse = " / ")

add_month_input_stamp <- function(table, checksums) {
  table[[month_input_stamp_column]] <- ""
  table[[month_input_stamp_column]][1L] <- month_input_stamp(checksums)
  table
}

month_choices <- function(report, state) {
  available <- report[["Review status"]] != "Review needed"
  model <- month_model_display(report)
  choices <- report[month_group_columns]
  names(choices) <- c("Release period", "State FIPS", "Measure", "Population")
  choices[["Published people"]] <- state$ESTIMATE_N
  choices[["State 90% margin (people)"]] <- state$MOE90_N
  choices[["Model people"]] <- ifelse(available, model$people, NA_real_)
  choices[["Model 95% lower (people)"]] <- ifelse(available, model$lower, NA_real_)
  choices[["Model 95% upper (people)"]] <- ifelse(available, model$upper, NA_real_)
  choices[["Overlap radius"]] <- ifelse(available, state$RADIUS, NA_real_)
  choices[["Next step"]] <- ifelse(available, "Choose a source.", report[["Checks to complete"]])
  for (column in month_choice_fields) choices[[column]] <- ""
  choices
}

month_choices_markdown <- function(choices, inputs) {
  columns <- c("Release period", "State FIPS", "Measure", "Population", "Published people")
  table <- choices[columns]
  notes <- c("Counts, margins and interval bounds are in people.",
             "Published state counts keep their 90% margin of error.")
  number <- function(values) {
    format(values, digits = 15L, trim = TRUE, scientific = FALSE,
           big.mark = ",", decimal.mark = ".", drop0trailing = TRUE)
  }
  table[["Published people"]] <- number(table[["Published people"]])
  table[["90% margin"]] <- number(choices[["State 90% margin (people)"]])
  available <- !is.na(choices[["Model people"]])
  if (any(available)) {
    table[["Model people"]] <- ifelse(available, number(choices[["Model people"]]), "")
    bounds <- paste(number(choices[["Model 95% lower (people)"]]), "to",
                    number(choices[["Model 95% upper (people)"]]))
    table[["95% interval"]] <- ifelse(available, bounds, "")
    notes <- c(notes, "Model results use 90% input margins and assume zero covariance between county errors.",
               "Model counts are rounded to people. Bounds are rounded outward with a lower limit of zero.")
    radius <- unique(choices[["Overlap radius"]][available])
    if (length(radius) == 1L) {
      notes <- c(notes, paste0("Overlap radius for model results: ", number(radius), "."))
    } else {
      table[["Overlap radius"]] <- ifelse(available, number(choices[["Overlap radius"]]), "")
    }
  }
  table[["Next step"]] <- choices[["Next step"]]
  notes <- c(notes, paste0("Input files: ", paste(basename(inputs), collapse = ", "), "."))
  package <- environment(audit_month)
  if (isNamespace(package)) {
    notes <- c(notes, paste0("benchmarkaudit version ", getNamespaceVersion(package), "."))
  }
  list(title = "# Monthly source choices", table = table, notes = notes)
}
