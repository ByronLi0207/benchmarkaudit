\name{full_affine_interval}
\alias{full_affine_interval}
\title{Minimax Interval with Freely Chosen Area and Benchmark Weights}
\description{
Choose every area coefficient and the benchmark coefficient to minimize the
largest prior-predictive error variance across a sampling overlap budget.
}
\usage{
full_affine_interval(local, benchmark, weights, benchmark_se, target,
                     radius, level = 0.95)
}
\arguments{
  \item{local}{A fitted Gaussian area-level model from \code{fit_local()}.}
  \item{benchmark}{One finite benchmark estimate on the scale defined by
  \code{weights}.}
  \item{weights}{Finite benchmark coefficients, one for each area.}
  \item{benchmark_se}{Finite positive marginal sampling standard error of the benchmark.}
  \item{target}{Nonzero finite target coefficients, one for each area.}
  \item{radius}{Upper bound on the multiple correlation between the benchmark
  sampling error and the area sampling errors, between zero and one.}
  \item{level}{Desired model-based coverage probability, strictly between zero and one.}
}
\details{
Supply vectors in the fitted area order. Any supplied area names follow the
same rules as in \code{benchmark_audit()}.

For prior mean \eqn{\mu}, direct estimates \eqn{y}, benchmark \eqn{z} and
target coefficients \eqn{t}, the center is
\deqn{t^\top\mu + a^\top(y-\mu) + b(z-w^\top\mu).}
The coefficients \eqn{a} and \eqn{b} minimize the maximum variance of the
prediction error over the covariance budget. With design covariance \eqn{D},
prior covariance \eqn{T}, benchmark standard error \eqn{s}, and
\eqn{q=\sqrt{a^\top D a}}, \eqn{u=s|b|}, the objective is
\deqn{(a+bw-t)^\top T(a+bw-t) + q^2 + u^2 + 2rqu.}
The sampling term is the minimum of the closed perspective
\eqn{(1-r)(q^2+u^2)+r[q^2/(1-p)+u^2/p]} over \eqn{0\le p\le 1}.
At the endpoints for positive radius, the singular terms are finite only
when the corresponding source coefficient is zero. Within the interval,
the problem at fixed \eqn{p} is a Gaussian linear prediction problem with
inflated sampling variances. The solver also checks the endpoint solutions.

With a very precise benchmark, rounding \eqn{b} can materially change the
target loading \eqn{t-a-bw}. The solver reevaluates the risk using the returned
coefficients. When rounding changes the risk appreciably, it also refits the
area coefficients at nearby representable benchmark coefficients.

Under fixed prior, design covariance and benchmark inputs, the centered
Gaussian error has variance no greater than the returned worst-case
variance for any sampling cross-covariance within the budget. The interval
therefore has at least the requested prior-predictive coverage, averaging
over the latent area quantities and sampling errors. The result compares
with \code{robust_interval()}, whose area coefficients are determined by a
single benchmark coefficient. By the minimax theorem, the optimal full
affine variance in real arithmetic equals the local posterior target variance multiplied by
one minus the least fractional gain from \code{benchmark_audit()}.
Under the same fixed Gaussian model, the real-arithmetic solution minimizes the
worst expected length among measurable intervals, including intervals with
data-dependent length, that meet the coverage level at every feasible covariance.
}
\value{
A list containing \code{center}, \code{lower}, \code{upper}, \code{sd},
\code{variance}, \code{half_width} and \code{level}. The worst-case error
standard deviation and variance come from the chosen center.
Each endpoint is moved outward by one representable step when ordinary
rounding would put it inside the interval defined by the center and half-width.
\code{area_weights} and \code{benchmark_weight} give its coefficients.
\code{worst_cross_cov} is a feasible sampling cross-covariance that attains
the selected rule's worst-case error variance up to numerical tolerance.
\code{perspective} gives the minimizing \eqn{p} for the selected rule
and is \code{NA} at radius zero. At a nonunique optimum the solver returns
one minimizer.
}
\references{
\emph{Covariance Intersection for Partially Correlated Random Vectors},
Section III. \doi{10.1109/TAC.2017.2718243}.

\emph{On General Minimax Theorems}, Theorem 3.4 and its corollary.
\doi{10.2140/pjm.1958.8.171}.
}
\seealso{\code{\link{benchmark_audit}()}, \code{\link{robust_interval}()}}
\examples{
local <- fit_local(c(11.3, 8.6), c(10, 9),
                   matrix(c(5, 1.2, 1.2, 3), 2),
                   matrix(c(2, .35, .35, 1.4), 2))
w <- c(1, 1)
t <- c(1, .3)
full <- full_affine_interval(local, 20.4, w, 2, t, radius = .5)
restricted <- robust_interval(local, 20.4, w, 2, t, radius = .5)
c(full = full$half_width, restricted = restricted$half_width)
}
