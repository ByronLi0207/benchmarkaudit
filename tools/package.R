# Build, check and install the standard source package in a local work directory.
main <- function() {
  mode <- match.arg(commandArgs(trailingOnly = TRUE)[1L], c("build", "check", "install"))
  root <- normalizePath(".")
  build <- file.path(root, ".build")
  dir.create(build, showWarnings = FALSE)
  metadata <- read.dcf(file.path(root, "DESCRIPTION"))
  contact <- Sys.getenv("PACKAGE_MAINTAINER")
  if (nzchar(contact)) {
    if (!grepl("^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]+$", contact)) {
      stop("PACKAGE_MAINTAINER has invalid syntax.", call. = FALSE)
    }
  } else {
    Sys.unsetenv("PACKAGE_MAINTAINER")
  }
  package <- metadata[1L, "Package"]
  archive <- paste0(package, "_", metadata[1L, "Version"], ".tar.gz")
  setwd(build)
  on.exit(setwd(root), add = TRUE)
  r <- file.path(R.home("bin"), "R")
  run <- function(args) {
    status <- system2(r, shQuote(args))
    if (status != 0L) quit(status = status)
  }
  run(c("CMD", "build", "--no-build-vignettes", root))
  if (!file.exists(archive)) stop("Package archive was not created.", call. = FALSE)
  if (mode == "check") {
    Sys.setenv("_R_CHECK_CRAN_INCOMING_REMOTE_" = "false")
    run(c("CMD", "check", "--no-manual", archive))
    log <- readLines(file.path(paste0(package, ".Rcheck"), "00check.log"))
    if (!any(log == "Status: OK")) stop("R CMD check did not report a clean status.", call. = FALSE)
  }
  if (mode == "install") {
    dir.create("library", showWarnings = FALSE)
    run(c("CMD", "INSTALL", "--library=library", archive))
  }
}

main()
