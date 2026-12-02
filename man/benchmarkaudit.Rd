\name{benchmarkaudit}
\alias{fit_local}
\alias{update_benchmark}
\alias{benchmark_audit}
\alias{robust_interval}
\title{Audit the Incremental Precision of a Noisy Linear Benchmark}
\description{
Fit a Gaussian area-level posterior, update it with a benchmark of known
sampling covariance, or audit sensitivity to a bound on unknown sampling
cross-covariance. A budget-only interval is available when the cross-covariance
is unavailable.
}
\usage{
fit_local(y, prior_mean, prior_cov, design_cov)

update_benchmark(local, benchmark, weights, benchmark_se, cross_cov,
                 target = NULL)

benchmark_audit(local, weights, benchmark_se, target, radius)

robust_interval(local, benchmark, weights, benchmark_se, target,
                radius, level = 0.95)
}
\arguments{
  \item{y}{Finite numeric vector of direct local estimates, one per area.}
  \item{prior_mean}{Prior mean vector for the true local quantities.}
  \item{prior_cov}{Symmetric positive-definite prior covariance matrix
  of the true local quantities.}
  \item{design_cov}{Symmetric positive-definite sampling covariance matrix
  for the local estimates. Non-diagonal matrices are accepted.}
  \item{local}{A fitted object from \code{fit_local()}.}
  \item{benchmark}{One finite benchmark estimate on the scale defined by
  \code{weights}.}
  \item{weights}{Finite coefficient vector mapping the true local quantities
  to the true benchmark.}
  \item{benchmark_se}{Finite, strictly positive marginal sampling standard
  error of the benchmark.}
  \item{cross_cov}{Finite vector of sampling covariances between the local
  estimates and the benchmark. Its joint sampling covariance must be positive
  semidefinite.}
  \item{target}{Finite vector of coefficients defining the linear quantity of
  interest. Audits and intervals require a nonzero target. The update accepts
  \code{NULL} to skip the target-specific variance calculation.}
  \item{radius}{Upper bound, from zero to one, on the multiple correlation
  between the benchmark sampling error and the local sampling errors. The
  squared radius bounds their linear explanatory power for the benchmark
  sampling error.}
  \item{level}{Desired model-based coverage probability, strictly between zero
  and one.}
}
\details{
The model treats the prior mean and covariance and the sampling covariance
inputs as fixed. Sampling errors are jointly Gaussian and independent of the
latent local quantities. Each sampling error has mean zero.

Provide inputs in the same area order. If area names are supplied on vectors
or covariance matrix axes, they must be unique, nonempty, and in the same
order across all named inputs. Unnamed inputs retain their positional
interpretation. Returned area vectors and matrices carry the resolved names.
A QR factorization of stacked precision roots is used for the local fit.
Target variances are evaluated from the resulting posterior factor.
For matched replicate estimates with a rank-deficient regional block,
\code{replicate_covariance()} provides explicit joint diagonal shrinkage
when that working design model is justified.

For \code{update_benchmark()}, an exact duplicate exists when the benchmark
shares the observed weighted sum of local estimates deterministically.
That update preserves the local posterior and rejects an observed benchmark
inconsistent with the duplicate model. Other singular joint sampling
covariances can yield an exact linear observation after removing the part of
the benchmark error that the local errors predict. Near the sampling Schur
boundary, the computation refines the covariance solve with compensated
products and evaluates the residual-corrected variance. The benchmark is
scaled internally to avoid squaring extreme units. An exact weight-sum
covariance identity at the canonical marginal standard error identifies a
duplicate. For correlated designs the solver bounds the effect of rounding
the cross-covariance and benchmark scale using the refined covariance solve.
Generated boundary covariances are checked with the signed Schur complement
and rounded inward when needed. Compensated products also preserve small
innovations. Innovation and innovation variance are returned in the original
benchmark units.

Pass \code{target} to the update to obtain the posterior variance of a
specific contrast directly from the conditional error components. This
preserves a small, representable contrast variance even when the rounded
entries of the dense posterior covariance lose that direction.

\code{benchmark_audit()} takes the smallest fractional posterior variance gain
over the admissible sampling cross-covariances. Each posterior in this
comparison conditions using the corresponding cross-covariance. The variance
baseline comes from the local posterior. The minimum cancellation radius may
exceed one, in which case its algebraic witness is outside the joint
positive-semidefinite set. The diagnostic is independent of the observed
benchmark value. The single-area case uses an analytic minimizer. For multiple
areas the relative-scale trust-region search uses independence as an admissible
reference point. A reported unit-radius witness can be rounded inward where
needed to preserve numerical feasibility.

\code{robust_interval()} uses the bound without knowing the actual
cross-covariance. It minimizes worst-case error variance within the family
whose center is the local posterior target mean plus a constant times the
benchmark minus its local posterior mean. Under the specified Gaussian
model it covers the target with at least the stated probability, averaging
over both latent quantities and sampling errors, for every cross-covariance
within the budget. The guarantee concerns this model-based average.
The benchmark weight is zero at and above the minimum cancellation radius.
The scalar search compares the point where proportional benchmark and target
loadings cancel, since the objective can have a kink there. The center and
error variance use the returned benchmark coefficient and the residual
loading it actually represents.
\code{full_affine_interval()} allows the area coefficients to vary as well.
}
\value{
\code{fit_local()} returns an object of class \code{benchmarkaudit_local}
with \code{y}, \code{prior_mean}, \code{prior_cov}, \code{design_cov},
posterior \code{mean} and \code{cov}, and local update matrix \code{gain}.
Additional entries cache matrix factorizations. The benchmark functions can
also use saved fits from earlier versions by rebuilding the factorizations.

\code{update_benchmark()} returns posterior \code{mean} and \code{cov},
the residualized \code{innovation} and its \code{innovation_variance},
the sampling-error \code{overlap}, and a logical \code{duplicate} flag. If
\code{target} is supplied, the list also contains \code{target_variance}.

\code{benchmark_audit()} returns \code{local_variance}, \code{independent_gain},
\code{guaranteed_gain}, \code{zero_gain_radius}, \code{zero_gain_witness},
\code{zero_gain_feasible}, \code{worst_cross_cov}, \code{worst_overlap} and
\code{solver_residual}. Gains are fractions. The worst cross-covariance is
an attaining vector within the requested budget, up to numerical tolerance.
The solver residual reports the minimized fractional comparison residual.

\code{robust_interval()} returns \code{center}, \code{lower}, \code{upper},
\code{sd} (the maximum error standard deviation for the selected center),
\code{benchmark_weight}, the residual \code{local_target} corresponding to
that coefficient, an attaining \code{worst_cross_cov},
\code{local_variance}, \code{level} and \code{half_width}. Each endpoint
is moved outward by one representable step when ordinary rounding would
put it inside \code{center} plus or minus \code{half_width}.
}
\seealso{\code{\link{full_affine_interval}()}, \code{\link{replicate_covariance}()}}
\examples{
y <- c(11.3, 8.6)
prior_cov <- matrix(c(5, 1.2, 1.2, 3), 2)
design_cov <- matrix(c(2, 0.35, 0.35, 1.4), 2)
local <- fit_local(y, c(10, 9), prior_cov, design_cov)
weights <- c(1, 1)
target <- c(1, 0.3)

audit <- benchmark_audit(local, weights, 2, target, radius = 0.5)
audit[c("independent_gain", "guaranteed_gain", "zero_gain_radius")]

update_benchmark(local, 20.4, weights, 2, c(0, 0))$mean
robust_interval(local, 20.4, weights, 2, target, radius = 0.5)
}
