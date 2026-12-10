\name{audit_table}
\alias{audit_table}
\title{Audit a Benchmark for a Regional Sum}
\usage{
audit_table(regions, benchmark, benchmark_se, radius, level = 0.95)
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
\code{radius}. The audit reports fractional variance gains, and the interval
uses the combination of the two totals with the smallest worst-case error
variance. Its coverage is for a fixed true total under the sampling model.

The CSV reader accepts a UTF-8 byte order mark, CRLF line endings, and blank
lines. Keep each record on one line. Use a decimal point and quote fields
containing comma thousands separators, for example \code{"1,250.50"}.
}
\value{
A list with \code{audit} and \code{interval}, as returned by
\code{\link{benchmark_audit}()} and \code{\link{robust_interval}()} for the
regional sum. Covariance witnesses are between the direct sum and benchmark.
}
\seealso{\code{\link{fit_local}()} for a model with a prior or a full regional
sampling covariance matrix.}
\examples{
x <- cchs_example()
regions <- data.frame(estimate = x$y, se = sqrt(diag(x$D)))
result <- audit_table(regions, x$z, x$s, radius = 0.6)
result$audit$guaranteed_gain
result$interval[c("lower", "upper")]
}
