\name{audit_table}
\alias{audit_table}
\alias{print.benchmarkaudit_table}
\title{Audit a Benchmark for a Regional Sum}
\usage{
audit_table(regions, benchmark, benchmark_se, radius, level = 0.95)

\method{print}{benchmarkaudit_table}(x, ..., details = FALSE)
}
\arguments{
  \item{regions}{A data frame or path to a UTF-8 CSV with columns
  \code{estimate} and \code{se}. Standard errors must be nonnegative and at
  least one must be positive. Optional \code{area} identifiers must be
  nonempty and unique. Column names are matched without case or surrounding
  spaces. Other columns are ignored.}
  \item{benchmark}{An estimate of the sum of the same regions, in the same units.}
  \item{benchmark_se}{Positive standard error of the benchmark.}
  \item{radius}{An assumed bound between zero and one on sampling overlap.}
  \item{level}{Central confidence level, strictly between zero and one.}
  \item{x}{An object returned by \code{audit_table()}.}
  \item{...}{Additional arguments passed to the print methods for the
  interval comparison and, when shown, the diagnostics.}
  \item{details}{Logical. Print the full audit and adopted interval diagnostics
  when \code{TRUE}.}
}
\description{
Audit the precision gain from a noisy benchmark and compute a robust interval
for the regional sum from published estimates and standard errors.
}
\details{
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

The default printout compares the three intervals and reports the reduction
in width from the direct interval to the adopted interval. The variance
reduction lower bound refers to updates computed with the true covariance
known and is measured relative to the direct total's variance. Its calculation
minimizes the variance reduction across the allowed covariances.
The diagnostic \code{audit$zero_gain_feasible} refers to the full radius range
from zero to one. At the supplied radius, zero variance reduction is possible
when \code{audit$zero_gain_radius <= radius}.

The CSV reader accepts a UTF-8 byte order mark, CRLF line endings, and blank
lines. Keep each record on one line. Use a decimal point and quote fields
containing comma thousands separators, for example \code{"1,250.50"}.
}
\value{
A list of class \code{benchmarkaudit_table} with these entries.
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
}
\seealso{\code{\link{fit_local}()} for a model with a prior or a full regional
sampling covariance matrix.}
\examples{
x <- cchs_example()
regions <- data.frame(estimate = x$y, se = sqrt(diag(x$D)))
result <- audit_table(regions, x$z, x$s, radius = 0.6)
print(result)
print(result, details = TRUE)
}
