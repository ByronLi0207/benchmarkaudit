format_month_number <- function(values) format(values, digits = 8L, trim = TRUE, decimal.mark = ".")

month_review_markdown <- function(table, notes, default_title, title, state_names) {
  if (!is.null(state_names)) {
    table$STATEFP <- month_state_labels(table$STATEFP, state_names)
    notes <- c(notes, paste0("State names come from ", month_markdown_escape(basename(state_names)), "."))
  }
  list(title = month_markdown_heading(title, default_title), table = table, notes = notes)
}

write_month_report <- function(report, output, csv, release_inputs = NULL, handoff = NULL,
                               keep_columns = character()) {
  temporary <- tempfile(".month-", tmpdir = dirname(output))
  on.exit(unlink(temporary))
  if (csv) {
    if (is.null(release_inputs)) {
      has_values <- vapply(report, function(values) any(!is.na(values) & nzchar(values)), logical(1))
      report <- report[has_values | names(report) %in% keep_columns]
    }
    quote_csv <- function(values) paste0('"', gsub('"', '""', values, fixed = TRUE), '"')
    columns <- lapply(report, function(values) {
      if (is.numeric(values)) {
        formatted <- formatC(values, width = 1L, digits = 15L, format = "g", decimal.mark = ".")
        formatted[is.na(values)] <- ""
        return(formatted)
      }
      quote_csv(values)
    })
    header <- paste0("\ufeff", paste(quote_csv(names(report)), collapse = ","))
    records <- do.call(paste, c(unname(columns), sep = ","))
    writeLines(enc2utf8(c(header, records)), temporary, useBytes = TRUE)
  } else {
    report <- handoff$table
    markdown_row <- function(values) paste0("| ", paste(values, collapse = " | "), " |")
    columns <- lapply(report, function(values) {
      if (is.numeric(values)) return(format_month_number(values))
      values <- gsub("&", "&amp;", values, fixed = TRUE)
      values <- gsub("<", "&lt;", values, fixed = TRUE)
      values <- gsub(">", "&gt;", values, fixed = TRUE)
      values <- gsub("\\", "\\\\", values, fixed = TRUE)
      gsub("|", "\\|", values, fixed = TRUE)
    })
    table <- c(markdown_row(names(report)), markdown_row(rep("---", ncol(report))),
               vapply(seq_len(nrow(report)), function(i) {
                 markdown_row(vapply(columns, `[`, character(1), i))
               }, character(1)))
    writeLines(enc2utf8(c(handoff$title, "", handoff$notes, "", table)),
               temporary, useBytes = TRUE)
  }
  if (!file.rename(temporary, output)) {
    stop("Cannot write ", output, ". Choose a writable output file.", call. = FALSE)
  }
}

audit_month <- function(counties, states, output, sources = NULL, review = NULL, signoff = FALSE,
                        replicates = FALSE, state_names = NULL, title = NULL,
                        keep_empty_columns = FALSE) {
  if (!is.character(output) || length(output) != 1L || is.na(output) ||
      !grepl("\\.(csv|md)$", ascii_tolower(output))) {
    stop("Give the output file a .csv or .md extension.", call. = FALSE)
  }
  output <- path.expand(output)
  if (!dir.exists(dirname(output)) || dir.exists(output)) {
    stop("Cannot write ", output, ". Choose a file in an existing folder.", call. = FALSE)
  }
  if (!is.null(sources) && (!is.character(sources) || length(sources) != 1L || is.na(sources))) {
    stop("Give sources as the path to one CSV file.", call. = FALSE)
  }
  if (!is.null(review) && (!is.character(review) || length(review) != 1L || is.na(review))) {
    stop("Give review as the path to one monthly review CSV file.", call. = FALSE)
  }
  if (!is.null(review) && !is.null(sources)) {
    stop("Use review to write source choices or sources to write a release.", call. = FALSE)
  }
  if (!is.logical(signoff) || length(signoff) != 1L || is.na(signoff) ||
      (signoff && is.null(sources))) {
    stop("Use signoff = TRUE with a source choices CSV file.", call. = FALSE)
  }
  if (!is.logical(replicates) || length(replicates) != 1L || is.na(replicates)) {
    stop("Set replicates to TRUE or FALSE.", call. = FALSE)
  }
  csv <- endsWith(ascii_tolower(output), ".csv")
  if (!is.logical(keep_empty_columns) || length(keep_empty_columns) != 1L || is.na(keep_empty_columns)) {
    stop("Set keep_empty_columns to TRUE or FALSE.", call. = FALSE)
  }
  if (keep_empty_columns && (!csv || !is.null(sources) || !is.null(review) || replicates)) {
    stop("Use keep_empty_columns = TRUE for a monthly review CSV based on input margins.",
         call. = FALSE)
  }
  if ((!is.null(state_names) || !is.null(title)) && (csv || !is.null(review))) {
    stop("Use state_names and title only for a Markdown review or release.",
         call. = FALSE)
  }
  if (!is.null(state_names) && (!is.character(state_names) || length(state_names) != 1L ||
                                is.na(state_names) || !nzchar(trim_audit_field(state_names)))) {
    stop("Give state_names as the path to one CSV file.", call. = FALSE)
  }
  if (!is.null(title) && (!is.character(title) || length(title) != 1L || is.na(title) ||
                         grepl("[\r\n]", title) || !nzchar(trim_audit_field(title)))) {
    stop("Give title as one nonblank line of text.", call. = FALSE)
  }
  paths <- c(counties, states, sources, review)
  if (file.exists(output) &&
      normalizePath(output) %in% normalizePath(c(paths, state_names), mustWork = FALSE)) {
    stop("Choose an output file that differs from the input files.", call. = FALSE)
  }
  track_inputs <- !is.null(review) || signoff
  data_paths <- c(counties, states)
  checksums <- if (track_inputs) month_input_md5(data_paths)
  input <- if (replicates) read_month_replicates(counties, states) else read_month_inputs(counties, states)
  if (track_inputs) {
    changed <- match(FALSE, checksums == month_input_md5(data_paths))
    if (!is.na(changed)) {
      stop(data_paths[changed], " changed during the run. Run the command again with a stable copy.",
           call. = FALSE)
    }
  }
  selection <- if (!is.null(sources)) {
    read_month_sources(sources, input$state, states, signoff, checksums)
  }
  if (replicates) {
    return(finish_month_replicates(input, output, csv, paths, review, selection, signoff, checksums,
                                   state_names, title))
  }
  county <- input$county
  state <- input$state
  groups <- split(seq_along(county$key), match(county$key, state$key))
  keys <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  rows <- lapply(seq_len(nrow(state$data)), function(i) {
    county_rows <- county$data[groups[[as.character(i)]], , drop = FALSE]
    state_row <- state$data[i, , drop = FALSE]
    state_se <- moe_to_se(state_row$MOE90_N)
    comparison <- tryCatch(
      audit_table(data.frame(estimate = county_rows$ESTIMATE_N, moe = county_rows$MOE90_N),
                  state_row$ESTIMATE_N, state_se, radius = state_row$RADIUS),
      error = function(error) {
        columns <- sQuote(state$labels[c("ESTIMATE_N", "MOE90_N")], q = FALSE)
        audit_table_error(state$rows[i], paste(columns, collapse = " or "), conditionMessage(error))
      }
    )
    review <- audit_row(comparison, units = "people",
                        design = list(county_calibrated = state_row$COUNTY_CALIBRATED,
                                      county_error_assumption = state_row$COUNTY_ERROR_ASSUMPTION,
                                      county_error_basis = state_row$COUNTY_ERROR_BASIS,
                                      radius_basis = state_row$RADIUS_BASIS))
    choice <- switch(audit_total_choice(review$benchmark_weight),
                     direct = "County sum", benchmark = "State estimate", weighted = "Weighted total")
    cbind(state_row[keys], data.frame(
      "Model choice" = choice,
      "Review status" = review$review_status,
      "Checks to complete" = review$review_checks,
      "Model estimate" = review$adopted_center,
      "Interval lower" = review$adopted_lower,
      "Interval upper" = review$adopted_upper,
      "Units" = review$units,
      "Confidence level" = review$level,
      "Input margin level" = 0.90,
      "County sum" = sum(county_rows$ESTIMATE_N),
      "Modeled county sum standard error" = sqrt(comparison$audit$local_variance),
      "State estimate" = state_row$ESTIMATE_N,
      "State standard error" = state_se,
      "State estimate weight" = review$benchmark_weight,
      "Counties calibrated to state" = review$county_calibrated,
      "County error model" = review$county_error_model,
      "County error assessment" = review$county_error_assumption,
      "County error basis" = review$county_error_basis,
      "Overlap radius" = review$radius,
      "Overlap radius basis" = review$radius_basis,
      check.names = FALSE
    ))
  })
  report <- do.call(rbind, rows)
  if (!is.null(review)) {
    check_month_review(review, report, state$key)
    choices <- month_choices(report, state$data)
    handoff <- if (!csv) month_choices_markdown(choices, paths)
    choices <- add_month_input_stamp(choices, checksums)
    write_month_report(choices, output, csv, handoff = handoff, keep_columns = month_choice_fields)
    cat(nrow(choices), " groups need a source choice. ",
        sum(report[["Review status"]] == "Review needed"), " have open model checks.\n",
        "Wrote ", output, "\n", sep = "")
    return(invisible(choices))
  }
  if (!is.null(selection)) {
    release <- month_release(report, state$data, selection)
    if (signoff && csv) release <- add_month_input_stamp(release, checksums)
    handoff <- if (!csv) {
      month_release_markdown(release, paths, signoff = signoff, checksums = checksums,
                             state_names = state_names, title = title)
    }
    write_month_report(release, output, csv, release_inputs = paths, handoff = handoff)
    ready <- sum(release[["Release status"]] == "Ready to publish")
    cat(ready, " of ", nrow(release), " groups ready to publish. ", nrow(release) - ready,
        " need review.\nWrote ", output, "\n", sep = "")
    return(invisible(release))
  }
  handoff <- if (!csv) {
    notes <- c("Estimates and intervals are in people. Input margins are 90% and model intervals are 95%.",
               "The model assumes zero covariance between county errors.")
    table <- report[c(keys, "Model choice", "Review status", "Model estimate")]
    table[["Model interval"]] <- paste(format_month_number(report[["Interval lower"]]), "to",
                                        format_month_number(report[["Interval upper"]]))
    table[["Checks to complete"]] <- report[["Checks to complete"]]
    month_review_markdown(table, notes, "# Monthly health review", title, state_names)
  }
  keep_columns <- if (keep_empty_columns) names(report) else character()
  write_month_report(report, output, csv, handoff = handoff, keep_columns = keep_columns)

  pending <- report[["Review status"]] == "Review needed"
  cat(sum(pending), " of ", nrow(report), " groups need review.\n", sep = "")
  cat("Wrote ", output, "\n", sep = "")
  invisible(report)
}

finish_month_replicates <- function(input, output, csv, paths, review, selection, signoff, checksums,
                                    state_names, title) {
  report <- month_replicate_report(input)
  csv_report <- report
  numeric_fields <- vapply(csv_report, is.numeric, logical(1))
  names(csv_report)[numeric_fields] <- paste0(names(csv_report)[numeric_fields], " (people)")
  gap_columns <- c("Estimate gap (people)", "Largest replicate gap (people)")
  rounded_gaps <- lapply(csv_report[gap_columns], signif, digits = 10L)
  clear <- report[["Design finding"]] == month_replicate_adoption
  pending <- sum(!clear)
  steps <- ifelse(clear, "Confirm the published state source.", report[["Design finding"]])
  design_evidence <- "The county sum matches the state estimate and all 80 replicates. Combining adds no precision."
  evidence <- ifelse(clear, design_evidence, "")
  notes <- c("Counts, gaps and 90% margins of error are in people.",
             "Design margins use 80 ACS replicates, a variance factor of 4/80 and a margin multiplier of 1.645.",
             "The published state margin must agree within 0.5 people for the published-state recommendation.",
             paste0("Input files: ", paste(basename(paths), collapse = ", "), "."))
  package <- environment(audit_month)
  if (isNamespace(package)) notes <- c(notes, paste0("benchmarkaudit version ", getNamespaceVersion(package), "."))
  keys <- c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE")
  if (!is.null(review)) {
    check_month_review(review, csv_report, input$state$key, rounded_numbers = rounded_gaps)
    choices <- report[keys]
    names(choices) <- c("Release period", "State FIPS", "State GEOID", "Measure", "Population")
    choices[["Published people"]] <- report[["State estimate"]]
    choices[["State 90% margin (people)"]] <- report[["Published state margin"]]
    choices[["Next step"]] <- steps
    choices$Evidence <- evidence
    table <- choices
    if (!any(nzchar(evidence))) table$Evidence <- NULL
    names(table)[names(table) == "State 90% margin (people)"] <- "State margin"
    handoff <- list(title = "# Monthly source choices", table = table, notes = notes)
    for (column in setdiff(month_choice_fields, "Evidence")) choices[[column]] <- ""
    choices <- add_month_input_stamp(choices, checksums)
    write_month_report(choices, output, csv, handoff = handoff, keep_columns = month_choice_fields)
    cat(nrow(choices), if (nrow(choices) == 1L) " group needs" else " groups need",
        " a source choice. ", pending, if (pending == 1L) " has an open design check." else " have open design checks.",
        "\nWrote ", output, "\n", sep = "")
    return(invisible(choices))
  }
  if (!is.null(selection)) {
    add_evidence <- clear & !nzchar(selection$evidence)
    selection$evidence[add_evidence] <- evidence[add_evidence]
    combine <- clear & !grepl(design_evidence, selection$evidence, fixed = TRUE)
    selection$evidence[combine] <- paste(evidence[combine], selection$evidence[combine])
    release <- month_release(report, input$state$data, selection, design_checks = steps)
    if (signoff && csv) release <- add_month_input_stamp(release, checksums)
    handoff <- if (!csv) {
      month_release_markdown(release, paths, signoff = signoff,
                             state_names = state_names, title = title, show_geoid = TRUE)
    }
    write_month_report(release, output, csv, handoff = handoff)
    ready <- sum(release[["Release status"]] == "Ready to publish")
    cat(ready, " of ", nrow(release), " groups ready to publish. ", nrow(release) - ready,
        " need review.\nWrote ", output, "\n", sep = "")
    return(invisible(release))
  }
  table <- report[c(keys, "Design finding")]
  for (label in c("County", "State")) {
    estimate <- if (label == "County") "County sum" else "State estimate"
    counts <- format(report[[estimate]], digits = 15L, trim = TRUE, scientific = FALSE,
                     big.mark = ",", decimal.mark = ".", drop0trailing = TRUE)
    margins <- formatC(report[[paste(label, "design margin")]], format = "f", digits = 2L,
                       big.mark = ",", decimal.mark = ".")
    table[[paste(label, "count and design margin")]] <-
      paste(counts, "+/-", trim_audit_field(margins))
  }
  table[["Published state margin"]] <- report[["Published state margin"]]
  table[["Largest replicate gap"]] <- report[["Largest replicate gap"]]
  handoff <- if (!csv) month_review_markdown(table, notes, "# Monthly replicate review", title, state_names)
  output_report <- csv_report
  if (csv) output_report[gap_columns] <- rounded_gaps
  write_month_report(output_report, output, csv, handoff = handoff)
  cat(sum(clear), " of ", nrow(report), " groups can use the published state estimate with no precision gain. ",
      pending, if (pending == 1L) " needs design review." else " need design review.",
      "\nWrote ", output, "\n", sep = "")
  invisible(csv_report)
}
