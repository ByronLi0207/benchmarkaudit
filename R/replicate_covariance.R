replicate_covariance <- function(deviations, scale, shrinkage = 0) {
  if (!is.matrix(deviations) || !is.numeric(deviations) ||
      !nrow(deviations) || !ncol(deviations)) {
    stop("deviations must be a nonempty numeric matrix with one row per estimate and one column per replicate.",
         call. = FALSE)
  }
  replicate_ids <- colnames(deviations)
  repeated_column <- anyDuplicated(replicate_ids)
  if (repeated_column > 0L) {
    id <- replicate_ids[repeated_column]
    first_column <- match(id, replicate_ids)
    stop("Replicate ID ", encodeString(id, quote = "'"),
         " is repeated in deviations at columns ", first_column, " and ", repeated_column,
         ". Supply each matched replicate column once.", call. = FALSE)
  }
  if (any(!is.finite(deviations))) {
    cell <- which(!is.finite(deviations), arr.ind = TRUE)[1, ]
    stop("deviations at row ", cell[1], ", column ", cell[2],
         " must be a finite numeric value. Supply the matching replicate deviation.", call. = FALSE)
  }
  if (!is.numeric(scale) || length(scale) != 1L || !is.finite(scale) || scale <= 0) {
    stop("scale must be a finite positive scalar.", call. = FALSE)
  }
  if (!is.numeric(shrinkage) || length(shrinkage) != 1L ||
      !is.finite(shrinkage) || shrinkage < 0 || shrinkage > 1) {
    stop("shrinkage must be a finite scalar in [0, 1].", call. = FALSE)
  }
  # Apply the scale before taking products when the unscaled Gram matrix
  # could overflow or lose small products that the scale would recover.
  if ((scale < 1 && max(abs(deviations)) > sqrt(.Machine$double.xmax / ncol(deviations))) ||
      (scale > 1 && any(deviations != 0 & abs(deviations) < sqrt(.Machine$double.xmin)))) {
    covariance <- tcrossprod(sqrt(scale) * deviations)
  } else {
    covariance <- scale * tcrossprod(deviations)
  }
  if (any(!is.finite(covariance))) {
    stop("The replicate covariance exceeds the numeric range. Check the scale and use smaller units for the deviations.",
         call. = FALSE)
  }
  if (shrinkage > 0) {
    variances <- diag(covariance)
    zero_variance <- match(TRUE, variances <= 0, nomatch = 0L)
    if (zero_variance > 0L) {
      stop("Replicate variance at row ", zero_variance,
           " must be positive for diagonal shrinkage. Check the deviations or use shrinkage = 0 to keep the singular covariance.",
           call. = FALSE)
    }
    covariance <- (1 - shrinkage) * covariance
    diag(covariance) <- variances
    tryCatch(chol(covariance), error = function(e) {
      stop("Shrinkage is too small to give a numerically positive definite covariance.", call. = FALSE)
    })
  }
  covariance
}
