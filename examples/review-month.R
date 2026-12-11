args <- commandArgs(trailingOnly = TRUE)
mode <- if (length(args) && startsWith(args[1L], "--")) args[1L] else ""
if ((!nzchar(mode) && !length(args) %in% c(3L, 4L)) ||
    (nzchar(mode) && (!mode %in% c("--selection", "--signed") || length(args) != 5L))) {
  stop("Run Rscript --vanilla examples/review-month.R ",
       "counties.csv states.csv [sources.csv] output.csv\n",
       "To write source choices, pass --selection counties.csv states.csv review.csv choices.csv.\n",
       "To record signoff, pass --signed counties.csv states.csv choices.csv release.md.",
       call. = FALSE)
}
library(benchmarkaudit)
if (mode == "--selection") {
  audit_month(args[2L], args[3L], args[5L], review = args[4L])
} else if (mode == "--signed") {
  audit_month(args[2L], args[3L], args[5L], sources = args[4L], signoff = TRUE)
} else if (length(args) == 3L) {
  audit_month(args[1L], args[2L], args[3L])
} else {
  audit_month(args[1L], args[2L], args[4L], sources = args[3L])
}
