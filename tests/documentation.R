if (identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
  test_guide_links_to_bug_reports <- function() {
    issue_url <- read.dcf("DESCRIPTION")[1L, "BugReports"]
    guide <- readLines("docs/results.md", encoding = "UTF-8")
    stopifnot(any(grepl(paste0("[GitHub issue tracker](", issue_url, ")"), guide, fixed = TRUE)))
  }
  test_guide_links_to_bug_reports()
  cat("PASS usage guide links to the package bug report destination\n")

  test_guide_uses_normal_quantile_for_90_percent_margins <- function() {
    guide <- readLines("docs/results.md", encoding = "UTF-8")
    stopifnot(any(grepl("`moe / qnorm(0.95)`", guide, fixed = TRUE)))
  }
  test_guide_uses_normal_quantile_for_90_percent_margins()
  cat("PASS usage guide gives the normal quantile for 90% margins\n")

  test_delaware_replicate_example <- function() {
    guide <- readLines("docs/results.md")
    heading <- match("## Audit published ACS margins", guide)
    next_heading <- which(seq_along(guide) > heading & startsWith(guide, "## "))[1L]
    section <- guide[(heading + 1L):(next_heading - 1L)]
    scripts <- which(section == "Rscript --vanilla -e '")
    stopifnot(length(scripts) == 2L)
    introduction <- paste(section[seq_len(scripts[1L] - 1L)], collapse = " ")
    stopifnot(grepl("zero precision", introduction, fixed = TRUE),
              grepl("zero covariance between counties", introduction, fixed = TRUE))

    # Use the source package and bundled file to run the documented script offline.
    end <- which(seq_along(section) > scripts[2L] & section == "'")[1L]
    script <- section[(scripts[2L] + 1L):(end - 1L)]
    example <- new.env()
    example$library <- function(package) invisible(NULL)
    example$system.file <- function(..., package) file.path("inst", ...)
    invisible(capture.output(eval(parse(text = script), envir = example)))
    stopifnot(example$point_difference == 0, example$max_replicate_difference == 0,
              isTRUE(all.equal(unname(example$se), rep(2561.452, 2L), tolerance = 1e-6)),
              isTRUE(all.equal(2 * qnorm(.975) * unname(example$se), rep(10040.71, 2L),
                               tolerance = 1e-6)),
              isTRUE(all.equal(example$overlap, 1)))
  }

  test_delaware_replicate_example()
}
