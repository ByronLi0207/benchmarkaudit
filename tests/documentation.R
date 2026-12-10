if (identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")) {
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

  test_readme_csv_download <- function() {
    readme <- readLines("README.md")
    guide <- readLines("docs/results.md")
    row <- readme[startsWith(readme, "| Download the example CSV |")]
    command <- strsplit(row, "`", fixed = TRUE)[[1L]][2L]
    expected <- paste("curl -fL -o regional-estimates.csv",
                      "https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv")
    stopifnot(identical(command, expected), command %in% guide)
  }

  test_readme_github_install_fallback <- function() {
    readme <- readLines("README.md")
    install <- match('remotes::install_github("ByronLi0207/benchmarkaudit")', readme)
    fallback <- match(paste0('remotes::install_url("https://github.com/ByronLi0207/',
                             'benchmarkaudit/archive/refs/heads/main.tar.gz")'), readme)
    stopifnot(is.finite(install), is.finite(fallback), fallback > install)
  }

  test_delaware_replicate_example()
  test_readme_csv_download()
  test_readme_github_install_fallback()
}
