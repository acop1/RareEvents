# RareEvents

This project compares logistic regression, random forest, XGBoost, and a multilayer perceptron on rare-event ranking, probability accuracy, and alert thresholds. The simulation uses 50 repetitions at each of four prevalence levels, with linear and nonlinear outcomes. The report also evaluates undersampling and post-hoc calibration at 1% prevalence and validates the models on a chronological credit-card fraud holdout.

## Render the Quarto report

Install R and Quarto, then install the R dependencies with this command.

```sh
Rscript -e 'install.packages(c("knitr", "rmarkdown", "ranger", "xgboost", "nnet"), repos = "https://cloud.r-project.org")'
```

The fraud validation reads `data/creditcardfraud.zip` directly. If you have an extracted copy at `data/creditcard.csv`, the report uses it first. To use a different copy, set `RARE_EVENTS_FRAUD_CSV` to the path to the CSV or ZIP.

The archive contains the original [Credit Card Fraud Detection dataset](https://www.kaggle.com/datasets/mlg-ulb/creditcardfraud) from the Machine Learning Group at the Université libre de Bruxelles and Worldline. The database is licensed under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/) and its contents under the [Database Contents License 1.0](https://opendatacommons.org/licenses/dbcl/1-0/).

Run these commands from the repository root.

```sh
quarto render Rare_Events.qmd --to html
open Rare_Events.html
```

Without the fraud data, the report renders the simulation and displays a note in the real-data section. The first render fits 2,000 simulation models and can take several minutes. Quarto caches the results. Changes to the R analysis script invalidate both caches, and changes to the fraud data invalidate the fraud cache.

The analysis lives in [Rare_Events.qmd](Rare_Events.qmd) and [scripts/rare_events.R](scripts/rare_events.R). The [starter CSV](data/synthetic_rare_events.csv) belongs to the earlier Python workflow. The R report generates fresh seeded samples and does not use that CSV.
