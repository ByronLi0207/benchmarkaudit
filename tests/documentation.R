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

  test_cchs_release_example_uses_full_overlap <- function() {
    guide <- readLines("docs/results.md", encoding = "UTF-8")
    heading <- match("## Compare two overlap bounds", guide)
    start <- which(seq_along(guide) > heading & guide == "Rscript --vanilla -e '")[1L]
    end <- which(seq_along(guide) > start & guide == "'")[1L]
    script <- sub("regional-example.csv", "examples/regional-estimates.csv",
                  guide[(start + 1L):(end - 1L)], fixed = TRUE)
    example <- new.env()
    example$library <- function(package) invisible(NULL)
    output <- capture.output(eval(parse(text = script), envir = example))
    stopifnot(identical(output[1:2], c(
      "At overlap radius 1, use the direct total.",
      "The adopted interval has the same width as the direct interval."
    )))
  }
  test_cchs_release_example_uses_full_overlap()
  cat("PASS usage guide leads with the full-overlap CCHS example\n")

  test_readme_states_direct_total_se_assumption <- function() {
    readme <- readLines("README.md", encoding = "UTF-8")
    heading <- match("## Check a regional total from a CSV", readme)
    end <- which(seq_along(readme) > heading & readme == "```sh")[1L]
    introduction <- paste(readme[(heading + 1L):(end - 1L)], collapse = " ")
    stopifnot(grepl("standard error assumes uncorrelated regional errors", introduction, fixed = TRUE),
              grepl("`radius = 1` for this release", introduction, fixed = TRUE))
  }
  test_readme_states_direct_total_se_assumption()
  cat("PASS README gives the regional error assumption and the CCHS release bound\n")

  test_readme_cchs_example_uses_full_overlap <- function() {
    readme <- readLines("README.md", encoding = "UTF-8")
    start <- match("Rscript --vanilla -e '", readme)
    end <- which(seq_along(readme) > start & readme == "'")[1L]
    script <- readme[(start + 1L):(end - 1L)]
    example <- new.env()
    example$library <- function(package) invisible(NULL)
    example$download.file <- function(url, destfile, ...) {
      stopifnot(file.copy("examples/regional-estimates.csv", destfile))
      invisible(0L)
    }
    output <- capture.output(eval(parse(text = script), envir = example))
    stopifnot(identical(output[1:2], c(
      "At overlap radius 1, use the direct total.",
      "The adopted interval has the same width as the direct interval."
    )))
    report <- which(seq_along(readme) > end & readme == "```text")[1L]
    stopifnot(identical(readme[report + 1:2], output[1:2]))
  }
  test_readme_cchs_example_uses_full_overlap()
  cat("PASS README example runs at full overlap and keeps the direct interval\n")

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
