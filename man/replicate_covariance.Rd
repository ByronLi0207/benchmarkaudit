\name{replicate_covariance}
\alias{replicate_covariance}
\title{Construct a joint covariance from matched replicate deviations}
\usage{replicate_covariance(deviations, scale, shrinkage = 0)}
\arguments{
  \item{deviations}{Numeric matrix with one row per estimate and one column
    per matched replicate. Column names, if supplied, must be unique.
    Subtract each full-sample estimate from its row
    of replicate estimates first. To regularize a joint design, append the
    benchmark's replicate deviations as the last row.}
  \item{scale}{Positive variance factor for the survey's replication design.}
  \item{shrinkage}{Fraction in \eqn{[0,1]} assigned to the diagonal. The
    default returns the unregularized replicate covariance.}
}
\description{
  Form \eqn{V=\mathrm{scale}\,EE^\top} for matched replicate deviations
  \eqn{E}. For positive shrinkage the off-diagonal entries are multiplied
  by one minus the fraction, with all marginal variances unchanged.
}
\details{
  Use the regional block, regional-to-benchmark column, and final
  diagonal entry of the same output for the working design covariance,
  cross-covariance, and benchmark variance. Diagonal shrinkage changes
  the modeled overlap and can break exact aggregation identities. It
  requires all replicate variances to be positive and can be too small
  to resolve numerical singularity. Exact duplicates warrant a model
  that preserves the known relationship.
}
\value{The covariance matrix, with row and column names from the input rows.}
\examples{
deviations <- rbind(c(1, -1), c(1, -1), c(2, -2))
replicate_covariance(deviations, scale = 1 / 2, shrinkage = .1)
}
