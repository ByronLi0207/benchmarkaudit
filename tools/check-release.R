# Compare the release files to a clean rebuild without updating them in place.
check_release <- function() {
  root <- normalizePath(".")
  build <- file.path(root, ".build")
  dir.create(build, showWarnings = FALSE)
  scratch <- tempfile("release-", tmpdir = build)
  dir.create(scratch)
  on.exit(unlink(scratch, recursive = TRUE))
  inputs <- c("R", "analysis", "inst", "tools", "Makefile", "runtime.lock")
  stopifnot(all(file.copy(file.path(root, inputs), scratch, recursive = TRUE)))
  dir.create(file.path(scratch, "docs"))
  dir.create(file.path(scratch, "validation"))
  cache <- shQuote(paste0("FIGURE_CACHE=", file.path(build, "uv-cache")))
  python <- shQuote(paste0("PYTHON_INSTALL=", file.path(build, "uv-python")))
  status <- system2("make", c("-C", shQuote(scratch), cache, python, "validation", "demo-report", "figures"))
  if (status != 0L) stop("Could not rebuild the release files", call. = FALSE)

  release_paths <- function(tree) {
    files <- list.files(file.path(tree, "validation"), recursive = TRUE)
    sort(c("docs/data.js", file.path("validation", setdiff(files, "README.md"))))
  }
  rebuilt <- release_paths(scratch)
  published <- release_paths(root)
  common <- intersect(rebuilt, published)
  old <- unname(tools::md5sum(file.path(root, common)))
  new <- unname(tools::md5sum(file.path(scratch, common)))
  changed <- common[is.na(old) | is.na(new) | old != new]
  drift <- sort(unique(c(setdiff(rebuilt, published), setdiff(published, rebuilt), changed)))
  if (length(drift)) {
    stop("Release differs from a clean rebuild:\n  ", paste(drift, collapse = "\n  "), call. = FALSE)
  }
  cat(sprintf("PASS %d published files match a clean rebuild byte for byte.\n", length(rebuilt)))
}

check_release()
