args <- commandArgs(trailingOnly = TRUE)
usage <- function() {
  stop("Run Rscript --vanilla examples/review-month.R ",
       "counties.csv states.csv [sources.csv] output.csv\n",
       "To write source choices, pass --selection counties.csv states.csv review.csv choices.csv.\n",
       "To record signoff, pass --signed counties.csv states.csv choices.csv release.md.\n",
       "Add --replicates before the input paths for ACS replicate counts.\n",
       "For a Markdown review or release, add --state-names names.csv or --title 'Report title'.",
       call. = FALSE)
}
options <- list()
seen <- character()
while (length(args) && startsWith(args[1L], "--")) {
  flag <- args[1L]
  if (flag %in% seen) usage()
  seen <- c(seen, flag)
  args <- args[-1L]
  if (flag %in% c("--state-names", "--title")) {
    if (!length(args) || startsWith(args[1L], "--")) usage()
    name <- if (flag == "--state-names") "state_names" else "title"
    options[[name]] <- args[1L]
    args <- args[-1L]
  } else if (flag == "--replicates") {
    options$replicates <- TRUE
  } else if (!flag %in% c("--selection", "--signed")) {
    usage()
  }
}
choosing <- "--selection" %in% seen
signed <- "--signed" %in% seen
if (!length(args) %in% c(3L, 4L) || (choosing && signed) ||
    ((choosing || signed) && length(args) != 4L)) usage()

if (choosing) {
  options$review <- args[3L]
} else if (length(args) == 4L) {
  options$sources <- args[3L]
  options$signoff <- signed
}
library(benchmarkaudit)
do.call(audit_month, c(list(args[1L], args[2L], tail(args, 1L)), options))
