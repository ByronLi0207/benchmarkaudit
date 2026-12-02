# Exercise both package entry points in a tree without Git metadata or a contact override.
main <- function() {
  root <- normalizePath(".")
  storage <- file.path(root, ".build")
  dir.create(storage, showWarnings = FALSE)
  archive <- tempfile("archive-test-", tmpdir = storage)
  dir.create(archive)
  on.exit(unlink(archive, recursive = TRUE), add = TRUE)

  files <- c("R", "man", "tests", "inst", "tools", "DESCRIPTION.in", "NAMESPACE",
             "Makefile", "runtime.lock")
  stopifnot(all(file.copy(file.path(root, files), archive, recursive = TRUE)))
  setwd(archive)
  on.exit(setwd(root), add = TRUE)
  Sys.unsetenv("PACKAGE_MAINTAINER")
  Sys.setenv(GIT_CEILING_DIRECTORIES = storage)
  status <- suppressWarnings(system2("git", c("rev-parse", "--show-toplevel"),
                                     stdout = TRUE, stderr = TRUE))
  stopifnot(!is.null(attr(status, "status")))
  for (target in c("check", "install")) {
    output <- suppressWarnings(system2("make", target, stdout = TRUE, stderr = TRUE))
    if (!is.null(attr(output, "status"))) {
      cat(output, sep = "\n")
      stop(sprintf("Archive regression: make %s failed without checkout metadata.", target),
           call. = FALSE)
    }
    cat(sprintf("PASS archive make %s without maintainer overrides.\n", target))
  }
  library(benchmarkaudit, lib.loc = ".build/library")
  stopifnot(isTRUE(all.equal(fit_local(3, 0, matrix(4), matrix(1))$mean, 2.4)))
}

main()
