args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 3L) {
  stop("Run Rscript --vanilla examples/review-month.R counties.csv states.csv review.csv",
       call. = FALSE)
}
library(benchmarkaudit)
audit_month(args[1L], args[2L], args[3L])
