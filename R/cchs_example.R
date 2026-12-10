count_prior <- function(size, center, shared_sd, area_sd) {
  list(mean = size * center,
       cov = diag((size * area_sd)^2) + tcrossprod(size * shared_sd))
}

make_targets <- function(labels, size, weights) {
  j <- which.max(size)
  contrast <- numeric(length(labels))
  contrast[j] <- 1
  list(total = list(label = "Aggregate", vector = weights),
       area = list(label = labels[j], vector = contrast))
}

cchs_example <- function(path = system.file("extdata", "cchs_bc.csv", package = "benchmarkaudit")) {
  records <- utils::read.csv(path, encoding = "UTF-8", check.names = FALSE)
  names(records) <- make.names(sub("^\ufeff", "", names(records)), unique = TRUE)
  is_aggregate <- records$geography == "British Columbia"
  aggregate <- records[is_aggregate, ]
  local <- records[!is_aggregate, ]
  stopifnot(nrow(aggregate) == 1L, all(local$percent > 0))
  labels <- sub(" Health Service Delivery Area, British Columbia$", "", local$geography)
  se <- function(frame) {
    (frame$count_upper_95 - frame$count_lower_95) / (2 * qnorm(.975) * 1000)
  }
  size <- local$count / (local$percent / 100) / 1000
  prior <- count_prior(size, .60, .025, .05)
  weights <- rep(1, nrow(local))
  data <- list(id = "cchs", label = "CCHS public margins", unit = "thousand people",
               unit_multiplier = 1000, y = local$count / 1000, z = aggregate$count / 1000,
               D = diag(se(local)^2), s = se(aggregate), w = weights, size = size,
               labels = labels, prior_mean = prior$mean, prior_cov = prior$cov,
               targets = make_targets(labels, size, weights))
  data$published <- data.frame(aggregate = aggregate$count, regional_sum = sum(local$count),
                               difference = aggregate$count - sum(local$count), areas = length(labels),
                               rounding_tolerance = 50 * (length(labels) + 1L),
                               approximate_se_ratio = data$s / sqrt(sum(diag(data$D))))
  data
}
