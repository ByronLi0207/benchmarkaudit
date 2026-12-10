\name{audit_month}
\alias{audit_month}
\title{Review a Monthly Health Release}
\usage{
audit_month(counties, states, output)
}
\arguments{
  \item{counties}{Path to a UTF-8 CSV with one row per county and group.}
  \item{states}{Path to a UTF-8 CSV with one row per state and group, including
  the survey design notes.}
  \item{output}{Path for one report. Use a \file{.csv} or \file{.md} extension.}
}
\description{
Compare county sums with state health estimates in people. Record the model
choice and open review checks in one report.
}
\details{
Both inputs use \code{PERIOD}, \code{STATEFP}, \code{GEOID},
\code{INDICATOR}, \code{UNIVERSE}, \code{ESTIMATE_N} and \code{MOE90_N}.
The group keys are \code{PERIOD}, \code{STATEFP}, \code{INDICATOR} and
\code{UNIVERSE}. Geographic IDs are kept as text. Use year and month as
\code{YYYY-MM}, or dates as \code{YYYY-MM-DD}, \code{YYYY/MM/DD} or
\code{MM/DD/YYYY}. Equivalent dates match.

The state table adds \code{COUNTY_CALIBRATED} (\code{yes}, \code{no},
\code{unknown}), \code{COUNTY_ERROR_ASSUMPTION} (\code{uncorrelated},
\code{correlated}, \code{unknown}), \code{COUNTY_ERROR_BASIS}, \code{RADIUS}
and \code{RADIUS_BASIS}. Blank assessments count as unknown. The basis fields
record the source of the county error assessment and the overlap bound.
Radius 1 uses the full range. Each group needs at least one positive county
margin and a positive state margin.

Header case and surrounding spaces are ignored. Blank rows are skipped.
Quote thousands separators and use a decimal point. Estimates and margins
are in people. The calculation uses 90\% input margins and 95\% output
intervals. It assumes zero covariance between county errors.

The console reports the review count, output path and keys that need review.
The CSV includes the design notes and omits columns with no values. The
modeled county sum standard error assumes zero covariance between county
errors. The Markdown table shows the keys, model results and open checks.
}
\value{
Invisibly returns the full data frame with one row per group in state
file order. It contains the original state keys, the modeled totals and
interval, the units and parameters, and the open design checks.
}
\seealso{\code{\link{audit_row}()} for review notes on a single result.}
