read_month_sources <- function(path, state, states_path) {
  required <- c(month_group_columns, "SOURCE")
  input <- read_audit_csv(path, required_columns = required, raw_values = TRUE, allow_empty = TRUE)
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
  list(values = replace(values[selected], is.na(selected), ""), rows = input$rows[selected], column = column,
       evidence = replace(evidence[selected], is.na(selected), ""))
}

month_release <- function(report, state, sources) {
  modeled <- sources$values == "model"
  published <- sources$values == "published state"
  blocked <- match(TRUE, modeled & report[["Review status"]] == "Review needed")
  if (!is.na(blocked)) {
    audit_table_error(sources$rows[blocked], sources$column,
                      "resolve the open model checks in the monthly review, choose published state, or leave it blank")
  }

  release <- report[c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")]
  names(release) <- c("Release period", "State FIPS", "State GEOID", "Measure", "Population")
  release[["Release status"]] <- ifelse(published | modeled, "Ready to publish", "Needs review")
  release$Source <- ifelse(published, "Published state", "")
  release$Source[modeled] <- paste0("Model: ", ascii_tolower(report[["Model choice"]][modeled]))
  release$People <- ifelse(published, state$ESTIMATE_N, NA_real_)
  release$People[modeled] <- round(report[["Model estimate"]][modeled])
  release[["Margin of error (people)"]] <- ifelse(published, state$MOE90_N, NA_real_)
  lower <- floor(report[["Interval lower"]])
  release[["Interval lower (people)"]] <- ifelse(modeled, pmax(0, lower), NA_real_)
  release[["Interval upper (people)"]] <- ifelse(modeled, ceiling(report[["Interval upper"]]), NA_real_)
  release[["Confidence (%)"]] <- ifelse(published, 90, ifelse(modeled, 95, NA_real_))
  release[["Overlap radius"]] <- ifelse(modeled, state$RADIUS, NA_real_)
  steps <- report[["Checks to complete"]]
  steps[!nzchar(steps)] <- "Choose a source."
  steps[published | modeled] <- ""
  steps[modeled & lower < 0] <- "The model interval extends below zero. The lower bound is shown as 0 people."
  release[["Next step"]] <- steps
  release$Evidence <- sources$evidence
  release
}

month_release_markdown <- function(report, inputs) {
  margin <- !is.na(report[["Margin of error (people)"]])
  interval <- !is.na(report[["Interval lower (people)"]])
  has_margin <- any(margin)
  has_interval <- any(interval)
  notes <- c("Counts, margins and interval bounds are in people.",
             if (has_margin) "Published state counts keep their 90% margin of error.",
             if (has_interval) c("Model results use a 95% interval.",
                                 "The model uses 90% input margins and assumes zero covariance between county errors."),
             paste0("Input files: ", paste(basename(inputs), collapse = ", "), "."))
  package <- environment(audit_month)
  if (isNamespace(package)) {
    notes <- c(notes, paste0("benchmarkaudit version ", getNamespaceVersion(package), "."))
  }
  number <- function(values) {
    format(values, digits = 15L, trim = TRUE, scientific = FALSE, big.mark = ",", decimal.mark = ".",
           drop0trailing = TRUE)
  }
  table <- report[c("Release period", "State FIPS", "Measure", "Population",
                    "Release status", "Source", "People")]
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
  list(table = table, notes = notes)
}
