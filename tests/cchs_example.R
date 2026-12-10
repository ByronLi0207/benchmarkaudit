from_source <- identical(Sys.getenv("BENCHMARKAUDIT_TEST_SOURCE"), "1")
if (!from_source) library(benchmarkaudit)

check_cchs_bom <- function() {
  bundled <- if (from_source) {
    file.path("inst", "extdata", "cchs_bc.csv")
  } else {
    system.file("extdata", "cchs_bc.csv", package = "benchmarkaudit")
  }
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  lines <- readLines(bundled, encoding = "UTF-8")
  lines <- sub("Fraser South", "Fraser S\u00f3uth", lines, fixed = TRUE)
  writeLines(enc2utf8(lines), path, useBytes = TRUE)
  expected <- cchs_example(path)
  stopifnot("Fraser S\u00f3uth" %in% expected$labels)
  lines[1L] <- paste0("\ufeff", lines[1L])
  writeLines(enc2utf8(lines), path, useBytes = TRUE)

  locale <- Sys.getlocale("LC_CTYPE")
  Sys.setlocale("LC_CTYPE", "C")
  actual <- tryCatch(cchs_example(path), finally = Sys.setlocale("LC_CTYPE", locale))
  stopifnot(identical(actual, expected))
}

check_cchs_bom()
cat("PASS CCHS CSV reads a UTF-8 BOM and area labels in the C locale\n")
