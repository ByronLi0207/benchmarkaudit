\name{cchs_example}
\alias{cchs_example}
\title{Load the British Columbia community-belonging example}
\usage{cchs_example(path = system.file("extdata", "cchs_bc.csv", package = "benchmarkaudit"))}
\arguments{
  \item{path}{Path to the bundled public-margin CSV or a copy with the same schema.}
}
\description{
  Load frozen public margins for the province and its health service
  delivery areas, with the working Gaussian prior and sampling inputs used
  in the benchmark overlap audit.
}
\details{
  Counts and standard errors are in thousands of people. The regional
  sampling covariance is diagonal, with marginal standard errors
  approximated from the survey's released 95\% interval widths. The
  public margins leave sampling cross-covariances unobserved.
}
\value{
  A list containing the direct area estimates \code{y}, provincial
  benchmark \code{z}, regional sampling covariance \code{D}, benchmark
  standard error \code{s}, aggregation weights \code{w}, prior mean
  \code{prior_mean}, prior covariance \code{prior_cov}, the examples in
  \code{targets}, area labels and sizes, and published-margin
  reconciliation.
}
\source{Statistics Canada, table 13-10-0972-01, \url{https://doi.org/10.25318/1310097201-eng}.}
\examples{
data <- cchs_example()
fit <- fit_local(data$y, data$prior_mean, data$prior_cov, data$D)
audit <- benchmark_audit(fit, data$w, data$s, data$targets$total$vector, .95)
audit$guaranteed_gain
}
