# Changelog

## Unreleased

- Stabilize gain and posterior covariance calculations at the overlap boundary and validate names on regional inputs.
- Support package checks and installation from source trees without Git metadata.
- Compare restricted intervals with benchmark-only and unrestricted affine intervals, check sensitivity to errors in the local covariance, and validate an ACS benchmark with one county withheld.
- Keep chart labels within the plot and put the overlap slider first.

## 0.1.0

- Add an audit of incremental variance reduction for a single noisy linear benchmark.
- Add a budget-only affine interval with a worst-case Gaussian model-based guarantee.
- Include frozen public summary data, numerical and simulation validation, and an offline interactive report.
