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
    format_number <- function(values) format(values, digits = 8L, trim = TRUE, decimal.mark = ".")
    if (!is.null(handoff)) {
      title <- handoff$title
      report <- handoff$table
      notes <- handoff$notes
    } else if (is.null(release_inputs)) {
      title <- "# Monthly health review"
      notes <- c("Estimates and intervals are in people. Input margins are 90% and model intervals are 95%.",
                 "The model assumes zero covariance between county errors.")
      report[["Model interval"]] <- paste(format_number(report[["Interval lower"]]), "to",
                                          format_number(report[["Interval upper"]]))
      report <- report[c("PERIOD", "STATEFP", "GEOID", "INDICATOR", "UNIVERSE", "Model choice",
                         "Review status", "Model estimate", "Model interval", "Checks to complete")]
    } else {
      title <- "# Monthly health release"
      release <- month_release_markdown(report, release_inputs)
      report <- release$table
      notes <- release$notes
    }
    markdown_row <- function(values) paste0("| ", paste(values, collapse = " | "), " |")
    columns <- lapply(report, function(values) {
      if (is.numeric(values)) return(format_number(values))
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
    writeLines(enc2utf8(c(title, "", notes, "", table)),
               temporary, useBytes = TRUE)
  }
  if (!file.rename(temporary, output)) {
    stop("Cannot write ", output, ". Choose a writable output file.", call. = FALSE)
  }
}

audit_month <- function(counties, states, output, sources = NULL, review = NULL, signoff = FALSE) {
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
  track_inputs <- !is.null(review) || signoff
  data_paths <- c(counties, states)
  checksums <- if (track_inputs) month_input_md5(data_paths)
  input <- read_month_inputs(counties, states)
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
  paths <- c(counties, states, sources, review)
  if (file.exists(output) && normalizePath(output) %in% normalizePath(paths, mustWork = FALSE)) {
    stop("Choose an output file that differs from the input files.", call. = FALSE)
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
  csv <- endsWith(ascii_tolower(output), ".csv")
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
    if (signoff) {
      if (csv) {
        release <- add_month_input_stamp(release, checksums)
      } else {
        handoff <- month_release_markdown(release, paths, signoff = TRUE, checksums = checksums)
        handoff$title <- "# Monthly health release"
      }
      write_month_report(release, output, csv, release_inputs = paths, handoff = handoff)
    } else {
      write_month_report(release, output, csv, release_inputs = paths)
    }
    ready <- sum(release[["Release status"]] == "Ready to publish")
    cat(ready, " of ", nrow(release), " groups ready to publish. ", nrow(release) - ready,
        " need review.\nWrote ", output, "\n", sep = "")
    return(invisible(release))
  }
  write_month_report(report, output, csv)

  pending <- report[["Review status"]] == "Review needed"
  cat(sum(pending), " of ", nrow(report), " groups need review.\n", sep = "")
  cat("Wrote ", output, "\n", sep = "")
  invisible(report)
}
