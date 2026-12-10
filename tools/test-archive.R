# Exercise both package entry points in a tree without Git metadata or a contact override.
main <- function() {
  root <- normalizePath(".")
  storage <- file.path(root, ".build")
  dir.create(storage, showWarnings = FALSE)
  archive <- tempfile("archive-test-", tmpdir = storage)
  dir.create(archive)
  on.exit(unlink(archive, recursive = TRUE), add = TRUE)

  files <- c("R", "man", "tests", "inst", "tools", "DESCRIPTION", "NAMESPACE",
             ".Rbuildignore", "LICENSE", "LICENCE", "Makefile", "runtime.lock")
  stopifnot(all(file.copy(file.path(root, files), archive, recursive = TRUE)))
  setwd(archive)
  on.exit(setwd(root), add = TRUE)
  Sys.unsetenv("PACKAGE_MAINTAINER")
  stopifnot(!file.exists(".git"))
  expect_success <- function(command, args, label) {
    output <- suppressWarnings(system2(command, args, stdout = TRUE, stderr = TRUE))
    if (!is.null(attr(output, "status"))) {
      cat(output, sep = "\n")
      stop(sprintf("Archive regression: %s failed without checkout metadata.", label), call. = FALSE)
    }
    cat(sprintf("PASS archive %s without maintainer overrides.\n", label))
  }
  dir.create(".build")
  expect_success(file.path(R.home("bin"), "R"), c("CMD", "INSTALL", "-l", ".build", "."),
                 "R CMD INSTALL")
  bug_reports <- packageDescription("benchmarkaudit", lib.loc = ".build", fields = "BugReports")
  stopifnot(identical(bug_reports, "https://github.com/ByronLi0207/benchmarkaudit/issues"))
  cat("PASS archive bug reports route.\n")
  loadNamespace("benchmarkaudit", lib.loc = ".build")
  fit_from_source <- getExportedValue("benchmarkaudit", "fit_local")
  stopifnot(isTRUE(all.equal(fit_from_source(3, 0, matrix(4), matrix(1))$mean, 2.4)))
  unloadNamespace("benchmarkaudit")
  # The analysis pin must not govern installation or standard package checks.
  writeLines("R=0.0.0", "runtime.lock")
  expect_success("make", "check", "make check")
  expect_success("make", "install", "make install")
  library(benchmarkaudit, lib.loc = ".build/library")
  stopifnot(isTRUE(all.equal(fit_local(3, 0, matrix(4), matrix(1))$mean, 2.4)))
  example <- cchs_example()
  fit <- fit_local(example$y, example$prior_mean, example$prior_cov, example$D)
  target <- example$targets$total$vector
  audit <- benchmark_audit(fit, example$w, example$s, target, radius = .95)
  interval <- robust_interval(fit, example$z, example$w, example$s, target, radius = .95)
  affine <- full_affine_interval(fit, example$z, example$w, example$s, target, radius = .95)
  stopifnot(!dir.exists("analysis"), round(100 * audit$independent_gain, 2) == 48.23,
            round(100 * audit$guaranteed_gain, 2) == 2.07,
            interval$half_width > 0, affine$half_width > 0)
  cat("PASS installed CCHS example with bundled public margins.\n")
}

main()
