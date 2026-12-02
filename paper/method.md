# Auditing one noisy benchmark in a Gaussian small-area model

A published aggregate can reuse local survey errors while carrying little additional information about a particular target. The audit computes a sharp variance-gain floor for a model that knows the true cross-covariance. It also constructs an interval that can be used when only an upper bound on overlap is available.

## Model and known-covariance update

Let $\theta\sim N(\mu,T)$, with $T\succ0$. Observe local direct estimates $y=\theta+e$ and a scalar benchmark $b=w^\top\theta+e_b$. The jointly Gaussian, centered sampling errors are independent of $\theta$, with covariance

$$
\operatorname{Var}\begin{pmatrix}e\\ e_b\end{pmatrix}
=\begin{pmatrix}D&c\\ c^\top&s^2\end{pmatrix},
\qquad D=LL^\top\succ0,\quad s>0.
$$

Here $L$ is the lower Cholesky factor. Write $x=L^{-1}c/s$. The Schur complement is $s^2(1-\|x\|^2)$, so the design is feasible if $\|x\|\le1$. The squared norm is the fraction of benchmark sampling variance explained by the best linear prediction from $e$. An overlap budget $r$ restricts $x$ to the ball $\|x\|\le r$.

Set $A=T(T+D)^{-1}$, $m=\mu+A(y-\mu)$ and $V=AD=(T^{-1}+D^{-1})^{-1}$. These are the regional shrinkage matrix, posterior mean and posterior covariance. Residualizing gives $z=b-c^\top D^{-1}y=h^\top\theta+\eta$, where $h=w-sL^{-\top}x$. The residual sampling error $\eta$ is independent of $e$ and $\theta$ because its covariance with each vanishes under the joint Gaussian model. Its variance is $s^2(1-\|x\|^2)$. For $J=h^\top Vh+s^2(1-\|x\|^2)>0$, conditioning on $z$ updates the mean by $Vh(z-h^\top m)/J$ and subtracts $Vhh^\top V/J$ from $V$. The fractional variance gain for a nonzero target $t^\top\theta$ is

$$
g(x)=\frac{(t^\top Vh)^2}{(t^\top Vt)J}.
$$

At $\|x\|=1$ and $h\ne0$, the residual supplies a noiseless linear observation. If $h=0$ there, then $c=Dw$, $s^2=w^\top Dw$ and $b=w^\top y$ almost surely. This is an exact duplicate with gain zero and an unchanged posterior. A conflicting benchmark value is incompatible with that deterministic model.

## Sharp gain floor and cancellation witness

Let $\ell=L^{-1}Vt$. The zero-gain condition is $\ell^\top x=t^\top Vw/s$. The closest point on this hyperplane to the origin is its orthogonal projection

$$
x_*=\frac{t^\top Vw}{s\,\ell^\top\ell}\ell,
\qquad r_*=\frac{|t^\top Vw|}{s\|\ell\|},
\qquad c_*=sLx_*.
$$

Thus a zero gain is attainable exactly when $r\ge r_*$, including the duplicate convention. The witness is mathematically admissible only if $r_*\le1$. For $r<r_*$, the numerator has no zero on the ball and the innovation variance is strictly positive throughout, even if the ball reaches the unit sphere. A zero denominator there would imply a duplicate and therefore a zero numerator.

Write $v=t^\top Vt$, $\alpha=t^\top Vw/(s\sqrt v)$, $u=\ell/\sqrt v$, $q=L^{-1}Vw/s$, $Q_0=1+w^\top Vw/s^2$ and $P=I-L^{-1}VL^{-\top}=L^\top(T+D)^{-1}L\succ0$. Then $g(x)=(\alpha-u^\top x)^2/Q(x)$, where $Q(x)=J/s^2=Q_0-2q^\top x-x^\top P x$. For a trial gain $k\ge0$, minimize over the ball

$$
f_k(x)=x^\top(uu^\top+kP)x-2(\alpha u-kq)^\top x+\alpha^2-kQ_0 .
$$

For $k>0$, this is a strictly convex trust-region problem. The minimizing point solves $(uu^\top+kP+\nu I)x=\alpha u-kq$, with $\nu\ge0$ and $\nu(\|x\|-r)=0$. If the unconstrained solution is outside the ball, a scalar root sets $\|x\|=r$. The norm of the solution decreases with $\nu$ to zero, as seen by diagonalizing the positive-definite matrix.

Since $f_k(x)=Q(x)(g(x)-k)$, its minimum is positive below the least gain, zero at that gain and negative above it. At $k=0$ the minimum is $(|\alpha|-r\|u\|)^2>0$. At $k=g(0)$ the minimum is nonpositive because $x=0$ is feasible. Continuity gives a sign-changing bracket for bisection, or an exact root at its upper endpoint. The implementation uses bracketed scalar root solving and returns the minimizing covariance $sLx$. At $r=0$ it uses $x=0$ directly. The variance-gain floor concerns a correctly specified update at each covariance in the ball. [Frontier and witnesses](../validation/frontier.csv) · [Numerical checks](../validation/checks.txt)

## An interval using the overlap budget

Hold the regional shrinkage fit fixed and choose a scalar coefficient $\lambda$ using the model inputs and budget. Center the interval at $\widehat{\psi}_\lambda=t^\top m+\lambda(b-w^\top m)$. For $a=t-\lambda w$, the prediction error is

$$
\widehat{\psi}_\lambda-t^\top\theta
=-a^\top(I-A)(\theta-\mu)+a^\top A e+\lambda e_b .
$$

Its prior-predictive mean is zero. The covariance of $(I-A)(\theta-\mu)-Ae$ is $(I-A)T(I-A)^\top+ADA^\top=V$, by independence and the local posterior covariance identity. Thus the error variance at $c$ is $a^\top Va+\lambda^2s^2+2\lambda a^\top A c$. Maximizing the last term over $c=sLx$, $\|x\|\le r$, gives the worst variance

$$
U_r(\lambda)=a^\top Va+\lambda^2s^2+
2|\lambda|sr\|L^\top A^\top a\|.
$$

Equality is attained by $x$ of norm $r$ parallel to $\operatorname{sign}(\lambda)L^\top A^\top a$ if this vector is nonzero. Also $L^\top A^\top a=L^{-1}Va$. The fit minimizes $U_r$ within this family. Convexity follows because it is the supremum of the convex quadratics given by each fixed covariance.

Put $\alpha_0=t^\top Vw$, $\gamma=s^2+w^\top Vw$. Subtracting $U_r(0)$ yields the sum of $\gamma\lambda^2-2\alpha_0\lambda$ and the nonnegative overlap penalty. A minimizer therefore lies between $0$ and $2\alpha_0/\gamma$, with the endpoints exchanged for negative $\alpha_0$. For $\alpha_0\ne0$, the directional derivative away from zero toward the independent coefficient $\alpha_0/\gamma$ has, per unit absolute weight, value $-2|\alpha_0|+2sr\|\ell\|$. The opposite derivative is positive. Hence zero minimizes $U_r$ exactly at $r\ge r_*$. This also holds when $\alpha_0=0$, since the quadratic baseline is then minimized at zero. Below the threshold the minimizer has nonzero weight and improves the worst variance over the regional interval.

At nominal level $1-\delta$, report $\widehat{\psi}_\lambda\pm\Phi^{-1}(1-\delta/2)\sqrt{U_r(\lambda)}$. Each fixed feasible $c$ yields a centered Gaussian error under the stated prior-predictive law, with variance bounded by $U_r$. The coverage bound holds uniformly over that covariance ball, averaging over $\theta$ and the sampling errors. For a fixed $\theta$, the error has bias $\beta=-a^\top(I-A)(\theta-\mu)$ and variance $\sigma^2=a^\top ADA^\top a+\lambda^2s^2+2\lambda a^\top A c$. With reported half-width $H$, the fixed-truth coverage is $\Phi((H-\beta)/\sigma)-\Phi((-H-\beta)/\sigma)$ when $\sigma>0$, and $\mathbf{1}\{|\beta|\le H\}$ at $\sigma=0$. The guarantee is sensitive to the prior, the stated sampling variances and the overlap budget. [Coverage and length](../validation/simulation.csv) · [Fixed-truth stress tests](../validation/conditional_stress.csv) · [Prior and covariance sensitivity](../validation/sensitivity.csv)

![Budget-only interval width savings across sampling-error correlations and prior scales for the provincial total and Fraser South.](../validation/sensitivity.png)

*Figure 1. Percentage reduction in full interval width relative to the regional-only model at an overlap budget of $r=0.70$. Each panel varies the common area-error correlation and the prior standard deviations. The dashed line marks the illustrative 5% width-saving threshold.* [Source table](../validation/sensitivity.csv)

## Design evidence and relation to prior work

The ACS Delaware case reconstructs the joint sampling covariance from matched state and county variance replicates, centered on each release estimate with the official SDR factor $4/80$. For the poverty count, the state equals the county sum both at the release and in every replicate, giving $c=Dw$ and $s^2=w^\top Dw$. The derived poverty rate uses each replicate's own denominator. A linear audit with shares frozen at the published denominators is a reference-weight approximation, with a nearly singular design covariance. In the CCHS example, published bootstrap interval widths supply approximate marginal standard errors. The cross-area and province–area covariances are unobserved in that table, so its budget is a sensitivity input. [Data and licences](../inst/extdata/README.md) · [ACS design results](../validation/acs_design.csv)

Gao, Li and Song bound the spectral norm of a normalized cross-covariance and solve a minimax linear unbiased fusion problem. Their allowance degree equals $r^2$ for a scalar second observation. Here the gain floor minimizes the incremental variance reduction of a covariance-specific posterior update, whereas the interval fixes a prior-based regional fit and minimizes worst error variance over one benchmark coefficient. The scalar benchmark makes both the cancellation threshold and the worst-variance term explicit. [Gao, Li and Song](https://ieeexplore.ieee.org/document/7302577/) · [Open derivation of the normalized constraint](https://confcats_isif.s3.amazonaws.com/web-files/event/proceedings/html/2014Proceedings/papers/fusion2014_submission_385/paper385.pdf)

Pfeffermann and Tiller model correlated survey errors in state-space benchmarking. Okonek and Wakefield discuss uncertainty from internal benchmarking and develop Bayesian fitting methods for uncertain external benchmarks. McGovern, Wilson and Wakefield incorporate same-source aggregate estimates into a unit-level likelihood. This audit operates on a single aggregate and area-level summaries under a fixed Gaussian prior, with cross-covariance supplied or bounded. [State-space benchmarking](https://doi.org/10.1198/016214506000000591) · [Bayesian benchmarking](https://arxiv.org/html/2203.12195) · [Direct-assisted unit-level modeling](https://doi.org/10.1093/jssam/smaf037)
