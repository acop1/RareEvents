"""Generate paired rare-event datasets for the four target prevalence levels."""

import argparse
import csv
import math
import random
from pathlib import Path

PREVALENCES = (0.20, 0.10, 0.05, 0.01)
COEFFICIENTS = (1.0, -0.8, 0.6, 0.4, 0.0)


def logistic(value):
    return 1 / (1 + math.exp(-value))


def calibrate_intercept(scores, prevalence):
    """Match the mean event probability to the target for these predictors."""
    log_odds = math.log(prevalence / (1 - prevalence))
    low = log_odds - max(scores)
    high = log_odds - min(scores)
    for _ in range(40):
        midpoint = (low + high) / 2
        mean_probability = sum(logistic(midpoint + score) for score in scores) / len(scores)
        if mean_probability < prevalence:
            low = midpoint
        else:
            high = midpoint
    return (low + high) / 2


def generate(output, rows, seed, repetitions):
    rng = random.Random(seed)
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", encoding="utf-8", newline="") as csv_file:
        writer = csv.writer(csv_file, lineterminator="\n")
        feature_names = [f"x{i + 1}" for i in range(len(COEFFICIENTS))]
        writer.writerow([
            "repetition", "target_prevalence", "sample_id", "split",
            *feature_names, "event",
        ])
        for repetition in range(1, repetitions + 1):
            features = [
                tuple(round(rng.gauss(0, 1), 6) for _ in COEFFICIENTS)
                for _ in range(rows)
            ]
            scores = [
                sum(coefficient * value for coefficient, value in zip(COEFFICIENTS, row))
                for row in features
            ]
            # Pair the splits and outcome draws across prevalence levels.
            test_indices = set(rng.sample(range(rows), max(1, rows // 5)))
            draws = [rng.random() for _ in range(rows)]
            for prevalence in PREVALENCES:
                intercept = calibrate_intercept(scores, prevalence)
                for index, (row, score, draw) in enumerate(zip(features, scores, draws)):
                    split = "test" if index in test_indices else "train"
                    event = int(draw < logistic(intercept + score))
                    writer.writerow([repetition, prevalence, index + 1, split, *row, event])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path("data/synthetic_rare_events.csv"))
    parser.add_argument("--rows", type=int, default=5000, help="Rows per prevalence and repetition")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--repetitions", type=int, default=1)
    args = parser.parse_args()
    if args.rows < 2 or args.repetitions < 1:
        parser.error("--rows must be at least 2 and --repetitions must be positive")
    generate(args.output, args.rows, args.seed, args.repetitions)


if __name__ == "__main__":
    main()
