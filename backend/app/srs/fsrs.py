"""FSRS-5 core formulas as small pure functions.

Reference: https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm
Grades: 1=Again, 2=Hard, 3=Good, 4=Easy. Stability S is in days; difficulty D is 1..10.
"""
import math

DECAY = -0.5
FACTOR = 19 / 81  # makes retrievability(S, S) == 0.9

DEFAULT_W = [
    0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575,
    0.1192, 1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315, 2.9898, 0.51655, 0.6621,
]

MIN_STABILITY = 0.01


def clamp_difficulty(d: float) -> float:
    return min(max(d, 1.0), 10.0)


def retrievability(elapsed_days: float, stability: float) -> float:
    """Probability of recall after `elapsed_days` for a memory with stability S."""
    return (1 + FACTOR * max(elapsed_days, 0.0) / stability) ** DECAY


def initial_stability(w: list[float], grade: int) -> float:
    return max(w[grade - 1], MIN_STABILITY)


def initial_difficulty(w: list[float], grade: int) -> float:
    return clamp_difficulty(w[4] - math.exp(w[5] * (grade - 1)) + 1)


def next_difficulty(w: list[float], d: float, grade: int) -> float:
    delta = -w[6] * (grade - 3)
    d_prime = d + delta * (10 - d) / 9                       # linear damping
    target = initial_difficulty(w, 4)
    return clamp_difficulty(w[7] * target + (1 - w[7]) * d_prime)  # mean reversion


def stability_after_success(w: list[float], d: float, s: float, r: float, grade: int) -> float:
    hard_penalty = w[15] if grade == 2 else 1.0
    easy_bonus = w[16] if grade == 4 else 1.0
    growth = (math.exp(w[8]) * (11 - d) * s ** (-w[9]) * (math.exp(w[10] * (1 - r)) - 1)
              * hard_penalty * easy_bonus)
    return s * (growth + 1)


def stability_after_lapse(w: list[float], d: float, s: float, r: float) -> float:
    s_new = w[11] * d ** (-w[12]) * ((s + 1) ** w[13] - 1) * math.exp(w[14] * (1 - r))
    return max(min(s_new, s), MIN_STABILITY)


def short_term_stability(w: list[float], s: float, grade: int) -> float:
    """Same-day review (FSRS-5 w17/w18)."""
    return max(s * math.exp(w[17] * (grade - 3 + w[18])), MIN_STABILITY)


def interval_days(stability: float, desired_retention: float, maximum: float) -> float:
    """Days until retrievability falls to `desired_retention` (== S when retention is 0.9)."""
    i = stability / FACTOR * (desired_retention ** (1 / DECAY) - 1)
    return min(max(i, 0.0), maximum)
