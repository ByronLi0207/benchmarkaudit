\name{audit_table}
\alias{audit_table}
\alias{moe_to_se}
\alias{audit_row}
\alias{print.benchmarkaudit_table}
\title{Audit a Benchmark for a Regional Sum}
\usage{
audit_table(regions, benchmark, benchmark_se, radius = 1, level = 0.95,
            moe_level = 0.90, ci_level = 0.95, csv2 = FALSE,
            benchmark_moe_level = moe_level)

moe_to_se(moe, level = 0.90)

audit_row(x, units = NA_character_, design = NULL, centers = FALSE)

\method{print}{benchmarkaudit_table}(x, ..., details = FALSE, design = NULL)
}
\arguments{
  \item{regions}{A data frame or path to a UTF-8 CSV with an \code{estimate}
  column and a supported uncertainty source. Exact \code{se} and \code{moe}
  headers take priority over aliases, with \code{se} first. Accepted aliases
  include \code{Point estimate}, \code{Standard error}, \code{CV},
  \code{CV \%}, \code{RSE (\%)}, \code{Relative standard error (\%)},
  and paired \code{Low CI} and \code{High CI}.
  Regional standard errors must be finite and nonnegative, with at least one
  positive value.
  Optional \code{area} identifiers must be nonempty and unique after trimming
  spaces and applying Unicode NFC. \code{Region} is an alias for \code{area}.
  Column names are matched without case or surrounding spaces, and aliases
  allow repeated horizontal spaces. Other columns are ignored. If an import
  appends a suffix such as \code{.1} to a matching data frame column, pass the
  original CSV to check the headers or rename the unrelated column.}
  \item{benchmark}{An estimate of the sum of the same regions, in the same units,
  or a UTF-8 CSV with exactly one data row. A benchmark CSV uses the same
  estimate and uncertainty headers as the regional input.}
  \item{benchmark_se}{Positive standard error of a numeric benchmark. If given a
  benchmark margin of error, convert it with \code{moe_to_se()}. Omit this
  argument when passing a benchmark CSV.}
  \item{radius}{An assumed bound between zero and one on sampling overlap.
  The default of one allows the full range.}
  \item{level}{Central confidence level, strictly between zero and one. For
  \code{audit_table()}, this is the level of the output intervals. For
  \code{moe_to_se()}, it is the level at which the margins were calculated.}
  \item{moe_level}{Central confidence level of the regional margins of error,
  strictly between zero and one. Used when the input has a \code{moe} column
  and no \code{se} column.}
  \item{ci_level}{Central confidence level of the input confidence limits,
  strictly between zero and one. Used when the limits supply the uncertainty.}
  \item{csv2}{Use \code{TRUE} for a regional CSV path with semicolon separators
  and decimal commas. The same format applies to a benchmark CSV if supplied.
  Omit thousands separators in these files.}
  \item{benchmark_moe_level}{Central confidence level, strictly between zero
  and one, for a benchmark CSV whose uncertainty comes from \code{moe}.
  Defaults to \code{moe_level}.}
  \item{moe}{Numeric vector of finite, nonnegative margins of error (half
  widths of two-sided normal intervals).}
  \item{x}{An object returned by \code{audit_table()}.}
  \item{units}{Optional nonempty label for the units of the input estimates.
  If omitted, the label is missing.}
  \item{centers}{Use \code{TRUE} to include the original direct and benchmark
  point estimates in the export. Recreate a previously saved audit if it
  predates these fields.}
  \item{...}{Additional arguments passed to the print methods for the
  interval comparison and, when shown, the diagnostics.}
  \item{details}{Logical. Print the full audit and adopted interval diagnostics
  when \code{TRUE}.}
  \item{design}{Optional list of design notes for the current result.
  Set \code{county_calibrated} to \code{"yes"}, \code{"no"} or
  \code{"unknown"} for calibration to this same benchmark. Set
  \code{county_error_assumption} to \code{"uncorrelated"},
  \code{"correlated"} or \code{"unknown"} for the available design assessment.
  Use \code{county_error_basis} for that assessment's source and
  \code{radius_basis} for the source of the assumed overlap bound. Use one
  string per field. Missing assessments default to \code{"unknown"}.}
}
\description{
Audit the precision gain from a noisy benchmark and compute a robust interval
for the regional sum from published estimates and uncertainties.
}
\details{
To recover a standard error from a margin of error, divide by the standard
normal quantile at probability \eqn{(1 + \mathrm{level})/2}. Published margins
and multipliers may be rounded. For example, ACS uses 1.645 for its 90\%
count margins, while the normal quantile is about 1.644854.
For CVs, multiply the fractional CV by the absolute estimate. In \code{CV},
bare values are fractions. In \code{CV \%}, bare values are percentages, and
either column accepts a trailing percent sign. RSE columns use percentages
with an optional percent sign and omit thousands separators. For symmetric
normal confidence limits, divide the full width by twice the normal quantile calculated at
\code{ci_level}. The limits must bracket the estimate and be symmetric around
it, allowing for rounding at the precision shown in text fields. For
asymmetric limits, supply the published standard error. Supply one uncertainty
source when using aliases.

Regional sampling errors are modeled as jointly normal and uncorrelated with
one another. The local estimate is the direct sum without shrinkage, and its
variance is the sum of the squared regional standard errors. Under this
working model, the overlap bound allows the correlation between the error of
the regional sum and the benchmark error to range from \code{-radius} to
\code{radius}. The adopted interval uses the combination of the two totals
with the smallest worst-case error variance. All three intervals cover a
fixed true total with at least the stated probability under the sampling
model and assumed bound. Their widths are based on the model's standard
errors before rounding the endpoints.

The default printout names the input columns, compares the three intervals,
and reports the reduction in width from the direct interval to the adopted
interval. It also shows full modeled widths at radii 0, 0.25, 0.5, 0.75, and 1
at the requested interval level. When the point
estimates match, it asks you to check whether the regional series was already
benchmarked. Matching point estimates alone give no information about the
error covariance. If the totals differ
by more than three times the largest standard error of their difference under
the overlap bound, the printout asks you to check the period and coverage
before choosing a total. The variance reduction lower bound refers to updates
computed with the true covariance known and is measured relative to the direct
total's variance. Its calculation minimizes the variance reduction across the
allowed covariances.
The diagnostic \code{audit$zero_gain_feasible} refers to the full radius range
from zero to one. At the supplied radius, zero variance reduction is possible
when \code{audit$zero_gain_radius <= radius}.

Supply the same \code{design} to \code{print()} and \code{audit_row()} to
record the assumptions and open checks alongside the modeled choice. The
calculation still assumes zero regional error covariance. Radius 1 covers
the full correlation range between the regional sum and the benchmark.
A radius below 1 calls for a design basis. Use the review status to identify
assumptions to check before publication.

The CSV reader accepts a UTF-8 byte order mark, CRLF line endings, and blank
lines. Keep each record on one line. In a comma-separated CSV, write fractions
with a decimal point, for example \code{0.420}, and quote numbers that use comma
thousands separators, for example \code{"1,250.50"}. With \code{csv2 = TRUE},
write the same values as \code{0,420} and \code{1250,50}. Unquoted \code{NA} is missing. Quote
\code{"NA"} for a literal area identifier.
}
\value{
\code{moe_to_se()} returns a numeric vector of standard errors in the input
units. \code{audit_table()} returns a list of class
\code{benchmarkaudit_table} with these entries.
\describe{
  \item{\code{audit}, \code{interval}}{The results of
  \code{\link{benchmark_audit}()} and \code{\link{robust_interval}()} for the
  regional sum. Covariance witnesses are between the direct sum and benchmark.}
  \item{\code{comparison}}{A data frame with the lower endpoint, upper
  endpoint, and full width for the direct total, the benchmark alone,
  and the adopted interval, all in the input units.}
  \item{\code{radius}}{The supplied overlap bound.}
  \item{\code{width_reduction}}{The fraction of the direct interval's width
  saved by adopting the robust interval.}
}
The print method returns \code{x} invisibly.

\code{audit_row()} returns a one-row data frame for export with
\code{write.csv(..., row.names = FALSE)}. It has these columns.
\describe{
  \item{\code{choice}}{The adopted total, recorded as \code{"direct"},
  \code{"benchmark"}, or \code{"weighted"}. If the printout warns that the
  totals are far apart, \code{"review"} asks you to check the period and
  coverage before choosing a total.}
  \item{\code{radius}, \code{level}, \code{units}}{The overlap radius,
  interval confidence level, and input units label.}
  \item{\code{direct_lower}, \code{direct_upper}, \code{direct_width}}{The
  direct total's endpoints and full width.}
  \item{\code{benchmark_lower}, \code{benchmark_upper}, \code{benchmark_width}}{The
  benchmark-alone endpoints and full width.}
  \item{\code{adopted_lower}, \code{adopted_upper}, \code{adopted_width}}{The
  adopted interval's endpoints and full width.}
  \item{\code{width_reduction}}{The fraction of direct interval width saved.}
  \item{\code{variance_reduction_lower_bound}}{The lower bound on the fraction
  of direct variance saved by updates with known covariance.}
  \item{\code{adopted_center}, \code{benchmark_weight}}{The modeled
  point estimate and its weight on the benchmark. When \code{choice} is
  \code{"review"}, use these and the interval endpoints for comparison.}
}
The endpoints and widths are in the input units and are returned at full
precision.

With \code{centers = TRUE}, the row also includes \code{direct_center}
and \code{benchmark_center}, in the input units.

With \code{design} supplied, the row also includes \code{county_calibrated},
\code{county_error_model}, \code{county_error_assumption},
\code{county_error_basis}, \code{radius_basis}, \code{review_status} and
\code{review_checks}. The status records whether any assumption checks
remain open from the supplied notes.
}
\seealso{\code{\link{audit_month}()} for a grouped release,
\code{\link{fit_local}()} for a model with a prior or a full regional sampling
covariance matrix.}
\examples{
x <- cchs_example()
regions <- data.frame(estimate = x$y, se = sqrt(diag(x$D)))
result <- audit_table(regions, x$z, x$s, radius = 1)
print(result)
print(result, details = TRUE)
audit_row(result, units = x$unit)
}
