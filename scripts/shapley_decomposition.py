"""
Exact Symmetric 4-Factor Shapley Revenue Decomposition
Governance: METRIC_DICTIONARY.md v1.0 (Section 6) & DATA_VALIDATION_ACCEPTANCE_CRITERIA.md (N12)
Identity: R = S * (P_id / S) * (O / P_id) * (R / O)
  - S: Candidate Sessions (M01)
  - P_id: Identified-order Purchasing Sessions (M07)
  - O: Identified Orders in S-context (M03)
  - R: Recorded Order Revenue USD in S-context (M04)
Arithmetic decomposition only; not causal attribution.
"""
from __future__ import annotations

import itertools
from typing import Any


FACTORS = ("S", "CVR", "O_per_P", "AOV")


def _extract_factors(period: dict[str, float]) -> tuple[bool, dict[str, float], str | None]:
    s = float(period["S"])
    p_id = float(period["P_id"])
    o = float(period["O"])
    r = float(period["R"])
    if s <= 0 or p_id <= 0 or o <= 0:
        return False, {"S": s, "P_id": p_id, "O": o, "R": r}, (
            "insufficient purchasing population for factor decomposition"
        )
    return True, {
        "S": s,
        "CVR": p_id / s,
        "O_per_P": o / p_id,
        "AOV": r / o,
        "R": r,
    }, None


def shapley_decompose_4factor(period_a: dict[str, float], period_b: dict[str, float]) -> dict[str, Any]:
    """
    Exact symmetric Shapley decomposition over all 24 permutations of the 4 factors.
    Returns contributions summing exactly to R_B - R_A, or suppresses when any denominator is 0.
    """
    ok_a, fa, msg_a = _extract_factors(period_a)
    ok_b, fb, msg_b = _extract_factors(period_b)
    r_a = float(period_a["R"])
    r_b = float(period_b["R"])
    delta_r = r_b - r_a

    if not ok_a or not ok_b:
        return {
            "suppressed": True,
            "reason": msg_a or msg_b,
            "R_A": r_a,
            "R_B": r_b,
            "delta_R": delta_r,
            "contributions": None,
        }

    totals = {k: 0.0 for k in FACTORS}
    perms = list(itertools.permutations(FACTORS))
    assert len(perms) == 24

    for perm in perms:
        state = {k: fa[k] for k in FACTORS}
        curr_r = state["S"] * state["CVR"] * state["O_per_P"] * state["AOV"]
        for factor in perm:
            state[factor] = fb[factor]
            next_r = state["S"] * state["CVR"] * state["O_per_P"] * state["AOV"]
            totals[factor] += (next_r - curr_r)
            curr_r = next_r

    contribs = {k: totals[k] / 24.0 for k in FACTORS}
    contrib_sum = sum(contribs.values())
    return {
        "suppressed": False,
        "R_A": r_a,
        "R_B": r_b,
        "delta_R": delta_r,
        "contribution_sum": contrib_sum,
        "reconciliation_diff": contrib_sum - delta_r,
        "contributions": contribs,
        "shares_of_change": (
            {k: contribs[k] / delta_r for k in FACTORS} if abs(delta_r) > 1e-12 else None
        ),
    }


def run_unit_tests() -> dict[str, Any]:
    p1 = {"S": 100000, "P_id": 1200, "O": 1320, "R": 92400.0}
    p2 = {"S": 115000, "P_id": 1495, "O": 1645, "R": 118440.0}

    res_12 = shapley_decompose_4factor(p1, p2)
    assert not res_12["suppressed"]
    assert abs(res_12["reconciliation_diff"]) < 1e-9, res_12

    # Equal periods -> 0
    res_eq = shapley_decompose_4factor(p1, p1)
    assert not res_eq["suppressed"]
    assert all(abs(v) < 1e-9 for v in res_eq["contributions"].values())

    # Swapping periods -> sign reversal
    res_21 = shapley_decompose_4factor(p2, p1)
    assert not res_21["suppressed"]
    for k in FACTORS:
        assert abs(res_12["contributions"][k] + res_21["contributions"][k]) < 1e-9

    # Zero-denominator suppression
    p_zero = {"S": 500, "P_id": 0, "O": 0, "R": 0.0}
    res_zero = shapley_decompose_4factor(p1, p_zero)
    assert res_zero["suppressed"] is True
    assert res_zero["contributions"] is None

    return {
        "test_forward_reconciliation_diff": res_12["reconciliation_diff"],
        "test_equal_periods_max_abs": max(abs(v) for v in res_eq["contributions"].values()),
        "test_swap_sign_reversal_max_diff": max(
            abs(res_12["contributions"][k] + res_21["contributions"][k]) for k in FACTORS
        ),
        "test_zero_denominator_suppressed": res_zero["suppressed"],
        "all_unit_tests_passed": True,
    }


if __name__ == "__main__":
    import json
    print(json.dumps(run_unit_tests(), indent=2))
