# Choosing an overlap bound

The bound `radius` ranges from 0 to 1. Its square is the largest share of the
benchmark's sampling variance that the regional sampling errors could explain.
With marginal standard errors alone, use 1 as the full-range comparison.
A smaller bound needs evidence about how the estimates were produced.

With aligned survey replicates, estimate the joint sampling covariance and use
the estimated overlap as a reference point for sensitivity analysis. Sampling
uncertainty means the estimate itself is insufficient as an upper bound. If
the regional covariance is rank deficient and you use regularization, use the
regional block, benchmark cross-covariance and benchmark variance from the same
joint matrix. Shrinkage changes the assumed overlap and can change an exact
additivity relationship. [Replicate covariance help](../man/replicate_covariance.Rd) · [Rank-deficiency experiment](../validation/review_rank_deficiency.csv)

## How much narrower is the interval?

In the [CSV example](../README.md#check-a-regional-total-from-a-csv), setting
`radius = 0.6` gives an interval about 103,641 people wide, 10.54% narrower
than the direct sum. At `radius = 1` the benchmark gets zero weight and the
width returns to about 115,849 people. These are fixed-total intervals under a
model with uncorrelated regional sampling errors. The published provincial count
and the sum of the regional counts differ by only 200 people, within rounding
tolerance. For an exhaustive partition with common replicate weights, the
unrounded counts would add in every replicate. The public Canadian margins
supply approximate standard errors and leave this relationship unobserved.
[Published counts](../validation/published_margins.csv) · [Statistics Canada table](https://doi.org/10.25318/1310097201-eng)

The prior-based sensitivity study uses synthetic sampling overlap at the same
survey scales. At `radius = 0.20` the budget-only interval for the total is
21.40% narrower than the regional model interval. At `radius = 0.95` it is
0.68% narrower. These width changes depend on the prior and sampling model.
[Width sensitivity table](../validation/sensitivity.csv) · [Sensitivity figure](../validation/sensitivity.png)

## When the calculation can fail

- A benchmark can repeat the regional sum. In the Delaware ACS example, the
  published state count and all 80 matched replicates equal the county sums.
  The fitted model gains zero from the duplicate. An independence assumption
  would suggest a 49.83% drop in variance. [ACS design results](../validation/acs_design.csv)
- A large overlap bound cannot correct a misspecified regional covariance. In
  one split-replicate fit the nominal 95% interval covered about 84.35% under
  the evaluation covariance even at `radius = 1`. [Metro split-replicate checks](../validation/review_acs_metro_calibration.csv)
- With a prior, coverage averages over the stated distribution of the true
  area values. A fixed-truth stress case with a large shift in one area gives
  that area's interval 81.56% analytic coverage. [Fixed-truth results](../validation/conditional_stress.csv)

The package handles one noisy linear benchmark and treats the supplied error
scales as known. Rates with varying denominator shares may require a model for
the weights. [Derivations and study details](../paper/method.md) · [Validation files](../validation/README.md)

Run `make validation` to recompute the study with the bundled data.
Run `make verify-demo` to compare the chart data with the validation tables,
`make browser-check` to exercise the chart, and `make check` for the standard
R package checks.
