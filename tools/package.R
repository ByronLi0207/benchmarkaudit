# Generate the contact field only in the local package staging directory.
main <- function() {
  mode <- match.arg(commandArgs(trailingOnly = TRUE)[1L], c("build", "check", "install"))
  root <- normalizePath(".")
  build <- file.path(root, ".build")
  dir.create(build, showWarnings = FALSE)
  scratch <- tempfile("source-", tmpdir = build)
  dir.create(scratch)
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  staged <- file.path(scratch, "benchmarkaudit")
  dir.create(staged)
  contents <- c("R", "man", "tests", "inst", "NAMESPACE")
  if (!all(file.copy(file.path(root, contents), staged, recursive = TRUE))) {
    stop("Could not stage the package files.", call. = FALSE)
  }
  git_value <- function(args) {
    out <- suppressWarnings(system2("git", args, stdout = TRUE, stderr = TRUE))
    if (is.null(attr(out, "status")) && length(out) == 1L) out else ""
  }
  contact <- Sys.getenv("PACKAGE_MAINTAINER")
  if (!nzchar(contact) && file.exists(file.path(root, ".git")) && nzchar(Sys.which("git"))) {
    contact <- git_value(c("log", "-1", "--format=%ae", shQuote("--author=^ByronLi0207 ")))
    if (!nzchar(contact) &&
        identical(git_value(c("config", "--local", "--get", "user.name")), "ByronLi0207")) {
      contact <- git_value(c("config", "--local", "--get", "user.email"))
    }
  }
  # R requires a syntactically valid field even for a local archive build.
  # The reserved domain supplies non-deliverable metadata for that case.
  if (!nzchar(contact)) contact <- paste("archive-build", "example.invalid", sep = "@")
  if (!grepl("^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+[.][A-Za-z]+$", contact)) {
    stop("PACKAGE_MAINTAINER or the repository author contact has invalid syntax.", call. = FALSE)
  }
  description <- readLines(file.path(root, "DESCRIPTION.in"))
  writeLines(sub("@MAINTAINER@", contact, description, fixed = TRUE),
             file.path(staged, "DESCRIPTION"))
  writeLines(c("YEAR: 2026", "COPYRIGHT HOLDER: ByronLi0207"), file.path(staged, "LICENSE"))
  setwd(build)
  on.exit(setwd(root), add = TRUE)
  r <- file.path(R.home("bin"), "R")
  run <- function(args) {
    status <- system2(r, shQuote(args))
    if (status != 0L) quit(status = status)
  }
  run(c("CMD", "build", "--no-build-vignettes", staged))
  archive <- "benchmarkaudit_0.1.0.tar.gz"
  if (!file.exists(archive)) stop("Package archive was not created.", call. = FALSE)
  if (mode == "check") {
    Sys.setenv("_R_CHECK_CRAN_INCOMING_REMOTE_" = "false")
    run(c("CMD", "check", "--no-manual", archive))
    log <- readLines(file.path("benchmarkaudit.Rcheck", "00check.log"))
    if (!any(log == "Status: OK")) stop("R CMD check did not report a clean status.", call. = FALSE)
  }
  if (mode == "install") {
    dir.create("library", showWarnings = FALSE)
    run(c("CMD", "INSTALL", "--library=library", archive))
  }
}

main()
