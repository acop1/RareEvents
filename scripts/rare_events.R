model_names <- c("Logistic regression", "Random forest", "XGBoost", "MLP")
targets <- c(0.20, 0.10, 0.05, 0.01)

simulate_repetition <- function(n = 5000L, nonlinear = FALSE) {
  effects <- c(1, -0.8, 0.6, 0.4, 0)
  x <- matrix(rnorm(n * length(effects)), nrow = n)
  colnames(x) <- paste0("x", seq_along(effects))
  score <- drop(x %*% effects)
  if (nonlinear) {
    score <- score + 1.2 * x[, 1] * x[, 2] + 0.8 * (x[, 3]^2 - 1)
  }
  split <- rep("train", n)
  split[sample.int(n, n %/% 5L)] <- "test"
  draws <- runif(n)

  lapply(targets, function(target) {
    target_log_odds <- qlogis(target)
    intercept <- uniroot(
      function(a) mean(plogis(a + score)) - target,
      interval = target_log_odds - c(max(score), min(score))
    )$root

    data.frame(
      target_prevalence = target,
      sample_id = seq_len(n),
      split = split,
      x,
      event = as.integer(draws < plogis(intercept + score))
    )
  })
}


fit_scores <- function(train, test, features) {
  x <- as.matrix(train[features])
  new_x <- as.matrix(test[features])
  y <- train$event
  logistic <- glm(reformulate(features, response = "event"), data = train, family = binomial())
  forest <- ranger::ranger(
    x = x, y = factor(y, levels = 0:1), probability = TRUE,
    num.trees = 150L, num.threads = 1L
  )
  boosted <- xgboost::xgb.train(
    params = list(objective = "binary:logistic", max_depth = 3L, eta = 0.1,
                  tree_method = "hist", nthread = 1L, base_score = mean(y)),
    data = xgboost::xgb.DMatrix(x, label = y, nthread = 1L),
    nrounds = 100L, verbose = 0
  )
  scaled <- scale(x)
  center <- attr(scaled, "scaled:center")
  spread <- attr(scaled, "scaled:scale")
  spread[spread == 0] <- 1
  network <- nnet::nnet(
    scale(x, center, spread), y, size = 8L, entropy = TRUE,
    decay = 0.1, maxit = 300L, trace = FALSE
  )
  scores <- cbind(
    predict(logistic, test, type = "response"),
    predict(forest, data = new_x, num.threads = 1L)$predictions[, "1"],
    predict(boosted, xgboost::xgb.DMatrix(new_x, nthread = 1L)),
    drop(predict(network, scale(new_x, center, spread)))
  )
  stopifnot(all(is.finite(scores)), all(scores >= 0 & scores <= 1))
  colnames(scores) <- model_names
  attr(scores, "mlp_converged") <- network$convergence == 0
  scores
}

ranking <- function(probability, event) {
  ranked <- order(probability, decreasing = TRUE)
  ends <- cumsum(rle(probability[ranked])$lengths)
  tp <- cumsum(event[ranked])[ends]
  data.frame(recall = tp / sum(event), precision = tp / ends)
}

score_metrics <- function(probability, event, training_rate) {
  positives <- sum(event)
  negatives <- length(event) - positives
  stopifnot(positives > 0, negatives > 0)
  pr <- ranking(probability, event)
  flagged <- probability >= 0.5
  tp <- sum(event[flagged])
  brier <- mean((probability - event)^2)
  constant <- mean((training_rate - event)^2)
  c(
    roc_auc = (sum(rank(probability)[event == 1]) - positives * (positives + 1) / 2) /
      (positives * negatives),
    ap = sum(diff(c(0, pr$recall)) * pr$precision),
    brier = brier, brier_skill = 1 - brier / constant,
    alerts = sum(flagged), precision = if (any(flagged)) tp / sum(flagged) else NA_real_,
    recall = tp / positives, f1 = 2 * tp / (sum(flagged) + positives)
  )
}

summarize_scores <- function(scores, event, training_rate) {
  metrics <- t(vapply(seq_len(ncol(scores)), function(i) {
    score_metrics(scores[, i], event, training_rate)
  }, numeric(8)))
  data.frame(model = colnames(scores), metrics, row.names = NULL)
}

logit_score <- function(probability) {
  qlogis(pmin(pmax(probability, 1e-6), 1 - 1e-6))
}

imbalance_scores <- function(train, test, features) {
  # A common stratified calibration split preserves the natural class mix.
  calibration_rows <- unlist(lapply(split(seq_len(nrow(train)), train$event), function(rows) {
    rows[sample.int(length(rows), max(1L, floor(length(rows) / 4)))]
  }))
  calibration <- train[calibration_rows, ]
  fit <- train[-calibration_rows, ]
  positive <- which(fit$event == 1L)
  negative <- which(fit$event == 0L)
  stopifnot(length(positive) > 0, length(negative) > 0)
  sampled <- negative[sample.int(length(negative), min(length(positive), length(negative)))]
  prediction_data <- rbind(calibration, test)
  raw <- fit_scores(fit, prediction_data, features)
  balanced <- fit_scores(fit[sort(c(positive, sampled)), ], prediction_data, features)
  test_rows <- nrow(calibration) + seq_len(nrow(test))
  calibrated <- balanced[test_rows, , drop = FALSE]
  for (i in seq_along(model_names)) {
    log_odds <- logit_score(balanced[seq_len(nrow(calibration)), i])
    if (length(unique(log_odds)) == 1L) {
      calibrated[, i] <- mean(calibration$event)
    } else {
      # A small ridge penalty on the slope keeps the fit finite under separation.
      event <- calibration$event
      fit_calibration <- optim(c(qlogis(mean(event)), 0), function(coefficients) {
        eta <- coefficients[1] + coefficients[2] * log_odds
        sum(pmax(eta, 0) + log1p(exp(-abs(eta))) - event * eta) +
          0.01 * coefficients[2]^2
      }, method = "BFGS", control = list(reltol = 1e-10))
      stopifnot(fit_calibration$convergence == 0)
      coefficients <- fit_calibration$par
      calibrated[, i] <- plogis(coefficients[1] + coefficients[2] * logit_score(calibrated[, i]))
    }
  }
  variants <- list("Original mix" = raw[test_rows, , drop = FALSE],
                   "Undersampled" = balanced[test_rows, , drop = FALSE],
                   "Undersampled + calibrated" = calibrated)
  do.call(rbind, lapply(names(variants), function(variant) {
    data.frame(variant, summarize_scores(variants[[variant]], test$event, mean(train$event)))
  }))
}

run_simulations <- function(n_repetitions = 50L) {
  results <- vector("list", n_repetitions)
  imbalance <- vector("list", n_repetitions)
  features <- paste0("x", 1:5)
  for (run in seq_len(n_repetitions)) {
    set.seed(2025L + run)
    linear <- simulate_repetition()
    set.seed(2025L + run)
    nonlinear <- simulate_repetition(nonlinear = TRUE)
    datasets <- c(linear, nonlinear)
    results[[run]] <- lapply(seq_along(datasets), function(i) {
      dataset <- datasets[[i]]
      train <- dataset[dataset$split == "train", ]
      test <- dataset[dataset$split == "test", ]
      set.seed(10000L + run * 10L + i)
      scores <- fit_scores(train, test, features)
      list(
        metrics = data.frame(
          run, scenario = if (i <= length(targets)) "Linear" else "Nonlinear",
          target = dataset$target_prevalence[1], train_events = sum(train$event),
          test_events = sum(test$event), test_rate = mean(test$event),
          mlp_converged = attr(scores, "mlp_converged"),
          summarize_scores(scores, test$event, mean(train$event))
        ),
        scores = scores, event = test$event
      )
    })
    dataset <- linear[[length(targets)]]
    set.seed(20000L + run)
    imbalance[[run]] <- imbalance_scores(
      dataset[dataset$split == "train", ], dataset[dataset$split == "test", ], features
    )
  }
  records <- unlist(results, recursive = FALSE)
  list(records = records, metrics = do.call(rbind, lapply(records, "[[", "metrics")),
       imbalance = do.call(rbind, imbalance))
}

mean_ci <- function(x) {
  margin <- qt(0.975, length(x) - 1) * sd(x) / sqrt(length(x))
  sprintf("%.3f [%.3f, %.3f]", mean(x), mean(x) - margin, mean(x) + margin)
}

comparison_table <- function(metrics) {
  groups <- split(metrics, list(metrics$target, metrics$model), drop = TRUE)
  table <- do.call(rbind, lapply(groups, function(group) {
    baseline <- subset(metrics, target == group$target[1] & model == model_names[1])
    paired <- baseline[match(group$run, baseline$run), ]
    data.frame(
      target = group$target[1], Model = group$model[1],
      `ROC AUC` = mean_ci(group$roc_auc), AP = mean_ci(group$ap),
      `AP difference vs. logistic` = mean_ci(group$ap - paired$ap),
      Brier = mean_ci(group$brier), `Brier skill` = mean_ci(group$brier_skill),
      check.names = FALSE
    )
  }))
  table <- table[order(-table$target, match(table$Model, model_names)), ]
  table$target <- sprintf("%.0f%%", 100 * table$target)
  names(table)[1] <- "Target rate"
  table
}

pool_predictions <- function(records) {
  list(event = unlist(lapply(records, "[[", "event")),
       scores = do.call(rbind, lapply(records, "[[", "scores")))
}

reliability <- function(probability, event) {
  breaks <- c(0, 0.003, 0.01, 0.03, 0.10, 0.25, 0.50, 1)
  bins <- cut(probability, breaks, include.lowest = TRUE)
  groups <- split(seq_along(event), bins, drop = TRUE)
  do.call(rbind, lapply(groups, function(rows) {
    data.frame(bin = as.character(bins[rows[1]]), count = length(rows),
               predicted = mean(probability[rows]), observed = mean(event[rows]))
  }))
}

threshold_metrics <- function(probability, event, cutoffs) {
  do.call(rbind, lapply(cutoffs, function(cutoff) {
    flagged <- probability >= cutoff
    tp <- sum(event[flagged])
    data.frame(cutoff, alerts = sum(flagged) / length(event) * 1000,
               precision = if (any(flagged)) tp / sum(flagged) else NA_real_,
               recall = tp / sum(event), f1 = 2 * tp / (sum(event) + sum(flagged)))
  }))
}

read_fraud <- function(path) {
  if (grepl("\\.zip$", path, ignore.case = TRUE)) {
    connection <- unz(path, "creditcard.csv", open = "rt")
    on.exit(close(connection))
    raw <- read.csv(connection)
  } else {
    raw <- read.csv(path)
  }
  features <- c("Time", paste0("V", 1:28), "Amount")
  stopifnot(all(c(features, "Class") %in% names(raw)),
            all(raw$Class %in% 0:1), all(is.finite(as.matrix(raw[features]))))
  raw <- raw[order(raw$Time), ]
  cutoff <- raw$Time[floor(nrow(raw) * 0.8)]
  data <- data.frame(raw[features], event = raw$Class)
  list(train = data[raw$Time <= cutoff, ], test = data[raw$Time > cutoff, ], features = features)
}
