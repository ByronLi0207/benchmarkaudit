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

When $t=\lambda_*w$, write the coefficient as $\lambda=q\lambda_*$, so the remaining loading is exactly $(1-q)t$. A minimizer has $q\in[0,1]$ because all variance terms increase for $q>1$ and any $q<0$ leaves at least the local-only variance. On $[0,1]$ the objective is the quadratic in $q$ given by $(1-q)^2 t^\top Vt+q^2\lambda_*^2s^2+2q(1-q)|\lambda_*|sr\|L^{-1}Vt\|$. The endpoint $q=1$ cancels the loadings in real arithmetic. With a very precise benchmark, even a rounding error in $\lambda$ can dominate the benchmark noise. The implementation computes the residual loading for the coefficient it returns and uses it to evaluate both the center and the risk. The reported endpoints round outward when needed to enclose the stated half-width.

At nominal level $1-\delta$, report $\widehat{\psi}_\lambda\pm\Phi^{-1}(1-\delta/2)\sqrt{U_r(\lambda)}$. Each fixed feasible $c$ yields a centered Gaussian error under the stated prior-predictive law, with variance bounded by $U_r$. The coverage bound holds uniformly over that covariance ball, averaging over $\theta$ and the sampling errors. For a fixed $\theta$, the error has bias $\beta=-a^\top(I-A)(\theta-\mu)$ and variance $\sigma^2=a^\top ADA^\top a+\lambda^2s^2+2\lambda a^\top A c$. With reported half-width $H$, the fixed-truth coverage is $\Phi((H-\beta)/\sigma)-\Phi((-H-\beta)/\sigma)$ when $\sigma>0$, and $\mathbf{1}\{|\beta|\le H\}$ at $\sigma=0$. The guarantee is sensitive to the prior, the stated sampling variances and the overlap budget. [Coverage and length](../validation/simulation.csv) · [Fixed-truth stress tests](../validation/conditional_stress.csv) · [Prior and covariance sensitivity](../validation/sensitivity.csv)

![Budget-only interval width savings across sampling-error correlations and prior scales for the provincial total and Fraser South.](../validation/sensitivity.png)

*Figure 1. Percentage reduction in full interval width relative to the regional-only model at an overlap budget of $r=0.70$. Each panel varies the common area-error correlation and the prior standard deviations. The dashed line marks the illustrative 5% width-saving threshold.* [Source table](../validation/sensitivity.csv)

## Full-affine interval

Freeing the regional coefficients gives the center $t^\top\mu+v^\top(y-\mu)+\lambda(b-w^\top\mu)$. Let $d=v+\lambda w-t$, $q=\sqrt{v^\top Dv}$ and $u=s|\lambda|$. The prior-predictive error variance at a fixed $c$ is $d^\top Td+q^2+u^2+2\lambda v^\top c$. Maximizing the cross term over the same covariance ball gives

$$
\begin{aligned}
W_r(v,\lambda)
&=d^\top Td+(1-r)(q^2+u^2)+r(q+u)^2,\\
(q+u)^2
&=\min_{0\le p\le1}\left\{\frac{q^2}{1-p}+\frac{u^2}{p}\right\}.
\end{aligned}
$$

The equality is Cauchy–Schwarz with equality at $p=u/(q+u)$ when $q+u>0$. Use the closed perspective at the endpoints, so $p=0$ keeps only local data and $p=1$ keeps only the benchmark. The resulting objective is jointly convex in $(v,\lambda,p)$ because each quadratic divided by its positive denominator is a convex perspective. Minimizing over $(v,\lambda)$ leaves a convex profile in $p$. At an interior $p$, a Gaussian update with independent variances $\bigl(1-r+r/(1-p)\bigr)D$ and $\bigl(1-r+r/p\bigr)s^2$ gives the minimizing coefficients. Writing $\gamma=p/(1-p)$ gives the inflation factors $1+r\gamma$ and $1+r/\gamma$ studied for two-source unbiased fusion by Wu, Cai and Fu. Here they apply to Bayesian prediction with a Gaussian prior on the areas. The profile derivative is $r\{q_p^2/(1-p)^2-u_p^2/p^2\}$ by the envelope theorem. Its endpoint limits and a bracketed scalar root select the minimizer. At $r=0$ the ordinary independent update solves the problem directly. [Wu, Cai and Fu, Section III](https://doi.org/10.1109/TAC.2017.2718243)

For nonzero $v$ and $\lambda$, a least favorable covariance is $c_*=rs\,\operatorname{sign}(\lambda)Dv/q$. At either endpoint, the support term vanishes and a feasible covariance can be chosen to make the unused coefficient stationary. Use $c_*=Dv\{w^\top T(t-v)\}/q^2$ for $\lambda=0$, or $c_*=T(t-\lambda w)/\lambda$ for $v=0$. At any feasible $c_*$, the ordinary block Gaussian optimal error variance is a lower bound on the minimax variance. The fitted worst variance is an upper bound. Their agreement, computed independently using the block covariance, certifies the reported solution up to numerical error. The same Gaussian half-width construction gives prior-predictive coverage uniformly on the ball for matched inputs. [Affine certificates](../validation/review_affine_certificates.csv) · [Independent checks](../validation/review_checks.txt)

The prediction-error variance is continuous and convex in $(v,\lambda)$ at each feasible $c$, and affine in $c$ at each fixed rule. The feasible covariance ellipsoid is compact and convex. Sion's minimax theorem exchanges the two optimizations. At a fixed $c$, the best affine rule is the Gaussian conditional mean, with residual variance $V_t[1-g(c)]$, where $V_t=t^\top Vt$. This holds at a singular covariance by projection onto the observed Gaussian linear space. Consequently

$$
\min_{v,\lambda}W_r(v,\lambda)=V_t\left[1-\min_{\|L^{-1}c/s\|\le r}g(c)\right].
$$

The real-arithmetic identity is a reference for `full_affine_interval()`. The package evaluates risk from the returned coefficients and refits the area weights at adjacent benchmark coefficients when rounding would materially change the risk. Its validation independently compares the fitted variance with block conditioning and with the audit's sharp gain floor. [Minimax theorem](https://doi.org/10.2140/pjm.1958.8.171) · [Package interface](../man/full_affine_interval.Rd)

### Worst expected length beyond affine intervals

Let $v_*$ be the common minimax variance and $c_*$ a maximizing known-covariance posterior variance. The latter is attained on the compact covariance set because that variance is the infimum of continuous affine-rule risks, hence upper semicontinuous. At $c_*$ the target conditional on the observations is Gaussian with constant variance $v_*>0$. The posterior of greatest variance stays positive because the independent covariance is feasible. Any interval of realized length $\ell$ contains conditional probability at most $H(\ell)=2\Phi(\ell/(2\sqrt{v_*}))-1$, attained by centering on the conditional mean. The function $H$ is increasing and concave for nonnegative $\ell$. Therefore any measurable interval with prior-predictive coverage at least $1-\delta$ at every feasible covariance satisfies

$$
1-\delta\le \mathbb{E}_{c_*}H(\ell)\le H(\mathbb{E}_{c_*}\ell),
\qquad \sup_c\mathbb{E}_c\ell\ \ge\ 2\sqrt{v_*}\,\Phi^{-1}(1-\delta/2).
$$

The full-affine constant-width interval attains this lower bound. It therefore minimizes worst expected length even among variable-length intervals with that uniform prior-predictive coverage constraint. Independent interval randomization can be included in the expectation. The argument treats the Gaussian prior and the marginal sampling model as known, and its coverage averages over latent area values. [Minimax theorem](https://doi.org/10.2140/pjm.1958.8.171)

The benchmark-only Bayesian rule is the $v=0$ endpoint, with $\lambda=t^\top Tw/(w^\top Tw+s^2)$. For the aggregate target $t=w$, the published benchmark with coefficient one is a separate direct interval. Under the default provincial-total scenario the full-affine interval is 110,708 people wide versus 111,107 for the restricted rule. At area-error correlation $0.20$, half the reference prior standard deviations and $r=0.95$, the full-affine fit selects the benchmark-only Bayesian endpoint. It saves 31.27% of the local-only width versus 24.66% for the restricted rule. Both comparisons use the prior-predictive error model with known inputs. [Matched comparisons](../validation/review_comparisons.csv)

The covariance stress keeps the same generating design while changing the fitted covariance. With default prior scale, true area-error correlation $0.20$ and a diagonal working covariance, the restricted provincial-total interval covers 81.32% in the prior-predictive calculation at $r=0.95$. The true cross-covariance is obtained by mapping the diagonal-fit cancellation direction through the true Cholesky factor. The stress checks the resulting width under the true correlated errors using analytic coverage and shared simulation draws, and also evaluates a fixed latent population away from its prior center. The overlap guarantee assumes the supplied marginal covariance $D$. [Covariance misspecification](../validation/review_covariance_stress.csv)

## Design evidence and relation to prior work

The ACS Delaware case reconstructs the joint sampling covariance from matched state and county variance replicates, centered on each release estimate with the official SDR factor $4/80$. For the poverty count, the state equals the county sum both at the release and in every replicate, giving $c=Dw$ and $s^2=w^\top Dw$. The analysis uses these identities after checking exact count additivity, avoiding independently rounded cross-products for the same algebraic quantities. The state poverty rate is also exactly reconstructible from the matched county numerators and denominators. Its nearly singular covariance in the linear audit concerns a different information set, county rates alone with weights frozen at their released denominator shares. In a complete partition with common survey weights, the unrounded survey counts add by construction. The CCHS bootstrap intervals supply approximate marginal standard errors and leave the joint design covariance unobserved. The $r=0.95$ CCHS case is a synthetic covariance sensitivity scenario. [Data and licences](../inst/extdata/README.md) · [ACS design results](../validation/acs_design.csv)

For $n$ areas and $R$ matched replicate deviations, the resulting sample covariance has rank at most $R$. When a regularized working design is appropriate, apply the same joint diagonal shrinkage $V_\eta=(1-\eta)V+\eta\operatorname{diag}(V)$ to the areas and benchmark. With positive marginal variances and $\eta>0$, this is positive definite and leaves marginal variances unchanged. A synthetic example with **81 areas and 80 replicates** recovers a full-rank working design. At $\eta=0.25$ the exactly additive raw overlap of 1 becomes **0.753** in the working model. The measured-radius interval gives **93.34%** coverage when evaluated under the raw model. A budget of 1 on the shrunk covariance gives **94.94%** in the same calculation. Joint shrinkage changes the marginal regional covariance as well as the overlap, so the working-model guarantee need not transfer to the raw design. [Shrinkage example](../validation/review_rank_deficiency.csv) · [Package interface](../man/replicate_covariance.Rd)

Holding $c$ fixed and replacing $D$ by its diagonal creates a working covariance that changes the aggregation identity. The variance of $e_b-w^\top e$ is $s^2-2w^\top c+w^\top Dw$. Its standard deviation in the Delaware count design is zero and rises to about 720 people under the diagonal working design. Both reference overlaps exceed the illustrative common budget of 0.95, so the two corresponding floors describe a sensitivity comparison at a hypothetical budget. [ACS covariance sensitivity](../validation/acs_design_sensitivity.csv)

The partial-partition check omits the county with the smallest published denominator, indexed by $h$, with retained counties indexed by $o$. For retained targets, express the omitted count as $\theta_h=\mu_h+P(\theta_o-\mu_o)+\eta$, with $P=T_{ho}T_{oo}^{-1}$ and $v_\eta=T_{hh}-T_{ho}T_{oo}^{-1}T_{oh}$. Then the shifted state benchmark $b-w_h(\mu_h-P\mu_o)$ has loading $w_o+w_hP^\top$, error variance $s^2+w_h^2v_\eta$, and sampling cross-covariance $c_o$. The reduced update agrees with direct conditioning in the original dimension. For a target involving the omitted count, direct conditioning evaluates the known-covariance comparison. The state count differs from the sum of the retained direct inputs by the withheld direct count exactly, so the joint update recovers the all-county result. This experiment varies the available inputs to a single release. [Partial-partition results](../validation/review_acs_partial.csv)

The Philadelphia metro case uses all three Delaware county counts and the published metro count as observations. Under the 2024 ACS geography, only New Castle County belongs to both areas. The benchmark's loading in the full model is one on New Castle and one on the combined count from the ten metro counties outside Delaware. County-component poverty counts outside Delaware are used to verify the metro geography at the point estimate and for all 80 replicate totals. The fit uses the metro count and the Delaware inputs, and integrates the outside latent count under a Gaussian prior with mean rate $0.12$, shared rate SD $0.02$, and area rate SD $0.04$. Published poverty-universe sizes scale these quantities as fixed inputs. Applying the same conditional Gaussian reduction as above preserves $c$ and adds the prior residual variance of the outside count to the benchmark variance. The resulting design overlap is 0.359 before integration and 0.0146 after integration, and the known-covariance variance gain for Delaware's total is 0.038%. Independent full-dimensional conditioning reproduces the reduced fit. [Metro design and gains](../validation/review_acs_metro.csv)

To vary the outside prior, write $N_j$ for the published outside-county population sizes. The baseline assigns variance $0.04^2(\sum_j N_j)^2$ to the idiosyncratic effect of their combined count. Independent county effects with the same county-specific rate SD instead give $0.04^2\sum_j N_j^2$. The common rate effect and county-to-metro sampling covariance are identical in the two calculations. This lowers the effective benchmark SE and raises the modeled known-covariance gain for Delaware's total from 0.038% to 0.146%. [Outside-prior sensitivity](../validation/review_acs_metro_prior.csv)

The published outside county counts also permit a finer observation set. Their joint matched-replicate covariance collapses to the same county–metro sampling covariance, and collapsing their county prior gives the prior used in the 0.146% calculation. Conditioning on all the county components under that same prior gives a 0.434% gain for Delaware's total. The posterior covariance from the component fit agrees with the Gaussian information-form calculation. Each comparison uses one of the two sets of additional observations. [County-component comparison](../validation/review_acs_metro_components.csv)

The 2015–2019 and 2020–2024 ACS survey windows have no collection years in common. Their published metro partition uses the same county FIPS codes in both geographic vintages, with the numerator and denominator point estimates and all 80 matched replicate counts adding exactly. The earlier release gives raw overlap 0.414 and the later release gives 0.359. Multiplying the earlier overlap by the later $s/s_{\mathrm{eff}}$ transfers only the radius in the effective model, giving cap 0.01686, above the later effective overlap 0.01462. Evaluate the older budget under the later county marginals, benchmark error scale, prior and joint covariance. The resulting Delaware-total interval has approximately 95.00% Gaussian prior-predictive coverage. A single successful transfer assesses stability across these releases. The two public survey releases do not observe the latent targets needed to check actual interval coverage. [Earlier ACS release](https://www.census.gov/programs-surveys/acs/data/variance-tables.2019.html) · [Cross-period transfer](../validation/review_acs_metro_vintage.csv)

To assess plug-in inputs, partition the 80 matched replicate columns by alternating odd/even columns and, separately, by the first and last halves. In each direction estimate the working joint covariance from one group by centering on the release estimates and applying $4/40$. Fit intervals at the measured effective overlap, the physical maximum $r=1$, and the model-based upper bound $s/s_{\mathrm{eff}}$ implied by $c^\top D^{-1}c\le s^2$ before marginalizing the independent outside residual. Evaluate the fit with the other group's covariance, with 50,000 Gaussian draws per scenario checking the analytic calculation. For the Delaware total the nominal 95% measured-radius rule gives 94.90–95.09% analytic coverage with alternating columns and 84.35–99.31% with contiguous halves. With the first half fitted and the last half evaluated, the $r=1$ result is also about 84.35%, because changing the radius leaves the working sampling covariance in place. The splits probe covariance sensitivity within one release. The primary simulation for CCHS likewise treats its empirically scaled prior, design covariance and benchmark error scale as fixed. [Split-replicate coverage](../validation/review_acs_metro_calibration.csv)

### Independent parametric refits

The refitting experiment uses two generating laws. The ACS law takes the metro and county joint covariance estimated from all 80 matched replicates and the aggregate outside prior. The CCHS law uses the released marginal scales and a synthetic cancellation direction at $r=0.95$. Each fit draws 80 independent Gaussian design-error vectors to re-estimate the joint sampling covariance and another 80 independently drawn latent area vectors to re-estimate the Gaussian prior mean and covariance. For the metro the prior refit includes the latent outside count, so the effective loading and residual variance also change between fits. The latent training draws represent a model scenario with an observed training population, rather than a feature of the released surveys.

There are 400 calibration fits and 800 independent evaluation fits for each law. The budget calibrated in simulation adds the nonnegative 95th percentile of the calibration errors $r_{\rm ref}-\widehat r$ to each measured raw radius and clips at one. The metro multiplies that cap by its fitted sampling-to-effective standard error ratio. Evaluation records the inclusion frequency for the generating raw radius. This calibration uses the known generating model, so it measures attainable calibration in the experiment. Applying it to another release requires a justified generating law or independent calibration evidence.

The regional-only, benchmark-only, restricted and full-affine rules are evaluated at their original widths and with width multipliers chosen on the calibration fits to target the same 95% mean coverage. The benchmark-only coefficient uses the same fitted prior and benchmark specification, with all area coefficients set to zero. Conditional on each fitted rule, the held-out Gaussian error has an exactly calculable mean and variance under the generating law, including the bias from estimating the prior mean. For each evaluation fit, 128 independent latent-and-sampling draws check its analytic probability, shared across methods, with simulation standard errors clustered by fit. In the CCHS scenario, the benchmark-only width averages **113,958 people** at **94.88%** evaluation coverage, compared with **115,076 people** at **94.93%** for the calibrated-budget restricted rule. [Radius calibration](../validation/review_refit_budgets.csv) · [Coverage and widths](../validation/review_refit_coverage.csv)

Compute the paired width difference relative to the restricted calibrated-budget rule within each evaluation fit and estimate the standard error from these same-fit differences. This standard error conditions on the calibration cohort. Four independently drawn calibration cohorts for each of the CCHS and ACS transfer scenarios show how the budget cushion, inclusion, width multipliers and paired differences vary while keeping evaluation fits fixed. A separate stress holds the original calibrated procedures fixed, increases the true common area-error correlation to 0.05, and maps the original normalized cancellation direction through the changed Cholesky factor. The true raw overlap is unchanged. At the widths calibrated under the original law, the restricted and full-affine rules then have 90.53% and 91.24% analytic coverage. The benchmark-only coverage of 94.88% is unchanged because the true marginal distribution of the benchmark and the prior remain the same. [Stress coverage and paired widths](../validation/review_refit_coverage.csv) · [Across-calibration variation](../validation/review_refit_calibration_repeats.csv)

For calibration with external survey data, use the joint replicate covariance and Gaussian prior scales from the 2015–2019 ACS release to specify the calibration law. Learn the overlap cushion and coverage-targeted width multipliers solely in that simulation. Generate independent evaluation fits and outcomes from the reference law based on 2020–2024 data. Compare inclusion of the generating raw overlap by the raw cap, and separately of the generating effective overlap by the effective cap. Each effective cap uses its fit's estimated ratio of sampling to effective benchmark SE. The earlier-trained cushion gives **94.4%** raw and **93.0%** effective inclusion. Both calibrated budget-only intervals cover about **94.95%** of Delaware totals under the later law. At equal calibration coverage, compare each method's mean width to regional-only and apply the previously specified **5%** threshold using the calibration cohort alone. No benchmark method passes for either target across the four earlier-release cohorts. The observed releases supply covariance and prior scale estimates, and independent simulated outcomes supply the coverage assessment. [External calibration budgets](../validation/review_refit_budgets.csv) · [External calibration comparison](../validation/review_refit_coverage.csv) · [Across-calibration variation](../validation/review_refit_calibration_repeats.csv)

Gao, Li and Song bound the spectral norm of a normalized cross-covariance and solve a minimax linear unbiased fusion problem. Their allowance degree equals $r^2$ for a scalar second observation. Here the gain floor minimizes the incremental variance reduction of a covariance-specific posterior update. The intervals minimize worst prior-predictive error variance over a restricted coefficient or, in the comparison, over all affine coefficients. This permits Gaussian prior shrinkage and gives a scalar perspective reduction with a checked least favorable covariance. [Gao, Li and Song](https://doi.org/10.1109/TSMC.2015.2487882) · [Open derivation of the normalized constraint](https://confcats_isif.s3.amazonaws.com/web-files/event/proceedings/html/2014Proceedings/papers/fusion2014_submission_385/paper385.pdf)

Pfeffermann and Tiller model correlated survey errors in state-space benchmarking. Okonek and Wakefield discuss uncertainty from internal benchmarking and develop Bayesian fitting methods for uncertain external benchmarks. McGovern, Wilson and Wakefield incorporate same-source aggregate estimates into a unit-level likelihood. This audit operates on a single aggregate and area-level summaries under a fixed Gaussian prior, with cross-covariance supplied or bounded. [State-space benchmarking](https://doi.org/10.1198/016214506000000591) · [Bayesian benchmarking](https://arxiv.org/html/2203.12195) · [Direct-assisted unit-level modeling](https://doi.org/10.1093/jssam/smaf037)
