import argparse
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import(
    average_precision_score,
    brier_score_loss,
    precision_recall_curve,
    precision_score,
    recall_score,
    roc_auc_score,
)

FEATURES = ["X1", "X2", "X3", "X4", "X5"]

def main():
    parser = argparse.ArgumentParser(description= "Run the logistic regression baseline.")
    parser.add_argument("--data", type=Path, default=Path("data/synthetic_rare_events.csv"))
    parser.add_argument("--output-dir", type=Path, default=Path("results/baseline"))
    parser.add_argument("--repitition", type=int, default=1)
    args = parser.parse_args()

    data = pd.read_csv(args.data)
    data = data.loc[data["repitition"] == args.repitition]
    if data.empty:
        parser.error(r"Repitition {args.repitition} is missing from {args.data}.")

    results = []
    fig, axes = plt.subplots(2, 2, figsize=(9, 7), sharex=True, sharey=True)

    groups = data.groupby("target_prevalence", sort=True)
    for ax, (target, group) in zip(axes.flat, reversed(list(groups))):
        train = group.loc[group["split"] == "train"]
        test = group.loc[group["split"] == "test"]
        y_train = train["event"]
        y_test = test["event"]

        if y_train.nunique() != 2 or 