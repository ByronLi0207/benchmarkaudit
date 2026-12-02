replicate_covariance <- function(deviations, scale, shrinkage = 0) {
  if (!is.matrix(deviations) || !is.numeric(deviations) ||
      !nrow(deviations) || !ncol(deviations) || any(!is.finite(deviations))) {
    stop("deviations must be a nonempty finite numeric matrix.", call. = FALSE)
  }
  if (!is.numeric(scale) || length(scale) != 1L || !is.finite(scale) || scale <= 0) {
    stop("scale must be a finite positive scalar.", call. = FALSE)
  }
  if (!is.numeric(shrinkage) || length(shrinkage) != 1L ||
      !is.finite(shrinkage) || shrinkage < 0 || shrinkage > 1) {
    stop("shrinkage must be a finite scalar in [0, 1].", call. = FALSE)
  }
  covariance <- scale * tcrossprod(deviations)
  if (any(!is.finite(covariance))) {
    stop("The replicate covariance exceeds the numeric range.", call. = FALSE)
  }
  if (shrinkage > 0) {
    variances <- diag(covariance)
    if (any(variances <= 0)) {
      stop("All replicate variances must be positive to use diagonal shrinkage.", call. = FALSE)
    }
    covariance <- (1 - shrinkage) * covariance
    diag(covariance) <- variances
    tryCatch(chol(covariance), error = function(e) {
      stop("Shrinkage is too small to give a numerically positive definite covariance.", call. = FALSE)
    })
  }
  covariance
}
