args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(3L, 4L)) {
  stop("Run Rscript --vanilla examples/review-month.R ",
       "counties.csv states.csv [sources.csv] output.csv",
       call. = FALSE)
}
library(benchmarkaudit)
if (length(args) == 3L) {
  audit_month(args[1L], args[2L], args[3L])
} else {
  audit_month(args[1L], args[2L], args[4L], sources = args[3L])
}
