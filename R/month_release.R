month_signoff_columns <- c("Reviewer", "Confirmed on", "Input version")

read_month_signoff <- function(input, chosen, matched) {
  columns <- c("Evidence", month_signoff_columns)
  signed <- as.data.frame(matrix("", nrow = length(matched), ncol = length(month_signoff_columns)))
  names(signed) <- month_signoff_columns
  if (!length(chosen)) return(signed)

  fields <- ascii_toupper(columns)
  table <- month_columns(input, fields)
  values <- lapply(table$data, function(column) month_note(column[chosen]))
  names(values) <- columns
  fixes <- c("enter the evidence for this source choice", "enter the reviewer name or ID",
             "enter the confirmation date", "enter the version of the county and state inputs")
  for (i in seq_along(columns)) {
    missing <- match(TRUE, !nzchar(values[[i]]))
    if (!is.na(missing)) {
      audit_table_error(input$rows[chosen[missing]], sQuote(columns[i], q = FALSE), fixes[i])
    }
  }
  values[["Confirmed on"]] <- month_period(values[["Confirmed on"]], input$rows[chosen],
                                            sQuote("Confirmed on", q = FALSE), allow_month = FALSE)
  signoff_row <- match(matched, chosen)
  destination <- which(!is.na(signoff_row))
  signed[destination, ] <- lapply(values[month_signoff_columns],
                                  function(column) column[signoff_row[destination]])
  signed
}

check_month_source_stamp <- function(input, checksums) {
  headers <- ascii_toupper(trim_audit_field(names(input$data)))
  field <- ascii_toupper(month_input_stamp_column)
  if (!any(headers %in% c(field, "PUBLISHED PEOPLE"))) return(invisible(NULL))

  column <- sQuote(month_input_stamp_column, q = FALSE)
  fix <- "Run the monthly review again and regenerate the source choices."
  if (!field %in% headers) {
    audit_table_error(input$header, column, paste("reviewed input stamp is missing.", fix))
  }
  table <- month_columns(input, field)
  values <- trim_audit_field(table$data[[field]])
  stamped <- which(nzchar(values))
  if (!length(stamped)) {
    audit_table_error(input$header, column, paste("reviewed input stamp is blank.", fix))
  }
  if (length(stamped) > 1L) {
    audit_table_error(input$rows[stamped[2L]], column, paste("keep one reviewed input stamp.", fix))
  }
  if (values[stamped] != month_input_stamp(checksums)) {
    audit_table_error(input$rows[stamped], column, paste("county or state input has changed.", fix))
  }
}

read_month_sources <- function(path, state, states_path, signoff = FALSE, checksums = NULL) {
  required <- c(month_group_columns, "SOURCE")
  input <- read_audit_csv(path, required_columns = required, raw_values = TRUE, allow_empty = TRUE)
  if (signoff) check_month_source_stamp(input, checksums)
  if ("EVIDENCE" %in% ascii_toupper(trim_audit_field(names(input$data)))) {
    required <- c(required, "EVIDENCE")
  }
  table <- month_columns(input, required, month_key_aliases)
  column <- sQuote(table$labels[["SOURCE"]], q = FALSE)
  keys <- month_keys(table$data[month_group_columns], input$rows, table$labels)
  key <- month_group_key(keys)
  duplicate <- anyDuplicated(key)
  if (duplicate) {
    audit_table_error(input$rows[duplicate], month_group_label(table$labels),
                      paste("keep one source row per group. First seen at", input$rows[match(key[duplicate], key)]))
  }
  unmatched <- match(FALSE, key %in% state$key)
  if (!is.na(unmatched)) {
    audit_table_error(input$rows[unmatched], month_group_label(table$labels),
                      paste("match a group in", states_path, "or remove this source row"))
  }
  values <- ascii_tolower(trim_audit_field(table$data$SOURCE))
  invalid <- match(FALSE, values %in% c("", "published state", "model"))
  if (!is.na(invalid)) {
    audit_table_error(input$rows[invalid], column, "enter published state, model, or leave it blank")
  }
  selected <- match(state$key, key)
  evidence <- if ("EVIDENCE" %in% required) trim_audit_field(table$data$EVIDENCE) else rep("", length(values))
  sources <- list(values = replace(values[selected], is.na(selected), ""), rows = input$rows[selected], column = column,
                  evidence = replace(evidence[selected], is.na(selected), ""))
  if (signoff) sources$signoff <- read_month_signoff(input, which(nzchar(values)), selected)
  sources
}

month_model_display <- function(report) {
  list(people = round(report[["Model estimate"]]),
       lower = pmax(0, floor(report[["Interval lower"]])),
       upper = ceiling(report[["Interval upper"]]))
}

month_release <- function(report, state, sources, design_checks = NULL) {
  modeled <- sources$values == "model"
  published <- sources$values == "published state"
  if (!is.null(design_checks) && any(modeled)) {
    audit_table_error(sources$rows[match(TRUE, modeled)], sources$column,
                      "choose published state or leave it blank for a replicate review")
  }
  blocked <- match(TRUE, modeled & report[["Review status"]] == "Review needed")
  if (!is.na(blocked)) {
    audit_table_error(sources$rows[blocked], sources$column,
                      "resolve the open model checks in the monthly review, choose published state, or leave it blank")
  }

  release <- report[c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")]
  names(release) <- c("Release period", "State FIPS", "State GEOID", "Measure", "Population")
  release[["Release status"]] <- ifelse(published | modeled, "Ready to publish", "Needs review")
  release$Source <- ifelse(published, "Published state", "")
  release$People <- ifelse(published, state$ESTIMATE_N, NA_real_)
  release[["Margin of error (people)"]] <- ifelse(published, state$MOE90_N, NA_real_)
  release[["Interval lower (people)"]] <- rep(NA_real_, nrow(release))
  release[["Interval upper (people)"]] <- rep(NA_real_, nrow(release))
  release[["Confidence (%)"]] <- ifelse(published, 90, ifelse(modeled, 95, NA_real_))
  release[["Overlap radius"]] <- rep(NA_real_, nrow(release))
  steps <- if (is.null(design_checks)) report[["Checks to complete"]] else design_checks
  steps[!nzchar(steps)] <- "Choose a source."
  steps[published | modeled] <- ""
  if (any(modeled)) {
    release$Source[modeled] <- paste0("Model: ", ascii_tolower(report[["Model choice"]][modeled]))
    display <- month_model_display(report)
    release$People[modeled] <- display$people[modeled]
    release[["Interval lower (people)"]][modeled] <- display$lower[modeled]
    release[["Interval upper (people)"]][modeled] <- display$upper[modeled]
    release[["Overlap radius"]][modeled] <- state$RADIUS[modeled]
    steps[modeled & report[["Interval lower"]] < 0] <-
      "The model interval extends below zero. The lower bound is shown as 0 people."
  }
  release[["Next step"]] <- steps
  release$Evidence <- sources$evidence
  release[names(sources$signoff)] <- sources$signoff
  release
}

month_state_names <- function(path) {
  fields <- c("STATEFP", "STATE_NAME")
  input <- read_audit_csv(path, required_columns = fields, raw_values = TRUE)
  aliases <- c(month_key_aliases[month_key_aliases == "STATEFP"], "STATE NAME" = "STATE_NAME")
  mapping <- month_columns(input, fields, aliases)
  values <- lapply(mapping$data, function(column) stringi::stri_trans_nfc(trim_audit_field(column)))
  for (field in fields) {
    missing <- match(FALSE, nzchar(values[[field]]))
    if (!is.na(missing)) {
      fix <- if (field == "STATEFP") "enter the original state FIPS key" else "enter the state name"
      audit_table_error(input$rows[missing], sQuote(mapping$labels[[field]], q = FALSE), fix)
    }
  }
  duplicate <- anyDuplicated(values$STATEFP)
  if (duplicate) {
    audit_table_error(input$rows[duplicate], sQuote(mapping$labels[["STATEFP"]], q = FALSE),
                      "keep one name per state FIPS key")
  }
  stats::setNames(values$STATE_NAME, values$STATEFP)
}

month_markdown_escape <- function(text) {
  text <- gsub("&", "&amp;", text, fixed = TRUE)
  text <- gsub("<", "&lt;", text, fixed = TRUE)
  text <- gsub(">", "&gt;", text, fixed = TRUE)
  gsub("([\\\\`*_\\[\\]~])", "\\\\\\1", text, perl = TRUE)
}

month_markdown_heading <- function(title, default) {
  if (is.null(title)) return(default)
  paste("#", gsub("#", "\\#", month_markdown_escape(trim_audit_field(title)), fixed = TRUE))
}

month_state_labels <- function(fips, path) {
  names_by_fips <- month_state_names(path)
  mapped <- unname(names_by_fips[stringi::stri_trans_nfc(trim_audit_field(fips))])
  has_name <- !is.na(mapped)
  fips[has_name] <- paste0(mapped[has_name], " (", fips[has_name], ")")
  fips
}

month_release_markdown <- function(report, inputs, signoff = FALSE, checksums = NULL,
                                   state_names = NULL, title = NULL, show_geoid = FALSE) {
  heading <- month_markdown_heading(title, "# Monthly health release")
  margin <- !is.na(report[["Margin of error (people)"]])
  interval <- !is.na(report[["Interval lower (people)"]])
  has_margin <- any(margin)
  has_interval <- any(interval)
  notes <- c("Counts, margins and interval bounds are in people.",
             if (has_margin) "Published state counts keep their 90% margin of error.",
             if (has_interval) c("Model results use a 95% interval.",
                                 "The model uses 90% input margins and assumes zero covariance between county errors."),
             if (!signoff || is.null(checksums)) {
               paste0("Input files: ", paste(basename(inputs), collapse = ", "), ".")
             })
  package <- environment(audit_month)
  if (isNamespace(package)) {
    notes <- c(notes, paste0("benchmarkaudit version ", getNamespaceVersion(package), "."))
  }
  number <- function(values) {
    format(values, digits = 15L, trim = TRUE, scientific = FALSE, big.mark = ",", decimal.mark = ".",
           drop0trailing = TRUE)
  }
  table <- report[c("Release period", "State FIPS", if (show_geoid) "State GEOID", "Measure", "Population",
                    "Release status", "Source", "People")]
  if (!is.null(state_names)) {
    table[["State FIPS"]] <- month_state_labels(table[["State FIPS"]], state_names)
    notes <- c(notes, paste0("State names come from ", month_markdown_escape(basename(state_names)), "."))
  }
  table$People <- ifelse(is.na(report$People), "", number(report$People))
  mixed_uncertainty <- has_margin && has_interval
  margin_label <- if (mixed_uncertainty) "90% margin +/-" else "Margin +/-"
  interval_label <- if (mixed_uncertainty) "95% interval" else "Interval"
  table$Uncertainty <- rep("", nrow(report))
  table$Uncertainty[margin] <- paste(margin_label, number(report[["Margin of error (people)"]][margin]))
  table$Uncertainty[interval] <- paste(interval_label, number(report[["Interval lower (people)"]][interval]),
                                       "to", number(report[["Interval upper (people)"]][interval]))
  radius <- unique(report[["Overlap radius"]][interval])
  if (length(radius) == 1L) {
    notes <- c(notes, paste0("Overlap radius for model results: ", number(radius), "."))
  } else if (length(radius) > 1L) {
    table[["Overlap radius"]] <- ifelse(interval, number(report[["Overlap radius"]]), "")
  }
  for (column in c("Next step", "Evidence")) {
    if (any(nzchar(report[[column]]))) table[[column]] <- report[[column]]
  }
  if (signoff) {
    # The file names and shared sign-off fields appear once above the table.
    if (!is.null(checksums)) {
      data_paths <- inputs[1:2]
      notes <- c(notes, paste0(c("County", "State"), " CSV ", month_markdown_escape(basename(data_paths)),
                                " has MD5 ", checksums, "."),
                 paste0("Source choices come from ", month_markdown_escape(basename(inputs[3L])), "."))
    }
    ready <- report[["Release status"]] == "Ready to publish"
    labels <- c("Reviewer", "Confirmation date", "Input version")
    for (i in seq_along(month_signoff_columns)) {
      column <- month_signoff_columns[i]
      values <- unique(report[[column]][ready])
      if (length(values) == 1L) {
        notes <- c(notes, paste0(labels[i], " for ready rows is ", month_markdown_escape(values), "."))
      } else if (length(values) > 1L) {
        table[[column]] <- report[[column]]
      }
    }
  }
  list(title = heading, table = table, notes = notes)
}
