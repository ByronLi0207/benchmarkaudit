# Run the package test files from a checkout, without installing dependencies.
for (file in sort(list.files("R", pattern = "[.]R$", full.names = TRUE))) source(file)
Sys.setenv(BENCHMARKAUDIT_TEST_SOURCE = "1")
tests <- sort(list.files("tests", pattern = "[.]R$", full.names = TRUE))
if (!length(tests)) stop("No tests found.", call. = FALSE)
for (file in tests) {
  cat("Running", file, "\n")
  source(file, local = new.env(parent = globalenv()))
}
