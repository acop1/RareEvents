# RareEvents
Rare event prediction is difficult not only because positives are scarce, but because common metrics and decision thresholds can hide poor performance. The project will test whether increasing model complexity from logistic regression to tree based models, boosting, and a neural network produces genuinely better rare event prediction.

## Synthetic data

The starter dataset at [`data/synthetic_rare_events.csv`](data/synthetic_rare_events.csv) contains one simulation repetition with 5,000 rows per target prevalence (20%, 10%, 5%, and 1%). Within a repetition, all four regimes share the predictor values and an 80/20 train–test split. The generator changes the logistic intercept to match the target mean event probability. Binary outcomes are sampled using a shared random draw per observation, so realized event rates can differ from their targets.

For each model run, select one `repetition` and `target_prevalence`, use `split` for the train–test assignment, and predict `event` from `x1` through `x5`. The predictors are sampled independently from a standard normal distribution, and `x5` has zero effect in the outcome model. The `sample_id` column identifies paired observations within a repetition.

Regenerate the starter CSV from the repository root using Python 3 and its standard library:

```sh
python3 scripts/generate_synthetic.py
```

Generate 50 repetitions in a separate file:

```sh
python3 scripts/generate_synthetic.py --repetitions 50 --output /tmp/rare_events_50.csv
```
