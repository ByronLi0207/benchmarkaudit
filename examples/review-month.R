args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 3L) {
  stop("Run Rscript --vanilla examples/review-month.R ",
       "examples/health-counties.csv examples/health-states.csv review.csv",
       call. = FALSE)
}
library(benchmarkaudit)
audit_month(args[1L], args[2L], args[3L])
