"""Independent indexed ranking oracle and deterministic boundary/order cases."""
from itertools import permutations, product
import json

from .common import integer


_INVALID = {"status": "error", "reason": "invalid_ranked_selection"}


def expected(value):
    if (not isinstance(value, dict)
            or any(key not in value for key in ("scores", "threshold", "limit"))
            or not isinstance(value["scores"], list)
            or not all(integer(score) for score in value["scores"])
            or not integer(value["threshold"])
            or not integer(value["limit"])
            or value["limit"] < 0):
        return dict(_INVALID)
    eligible = [[index, score] for index, score in enumerate(value["scores"])
                if score >= value["threshold"]]
    ranked = sorted(eligible, key=lambda item: (-item[1], item[0]))
    return {"status": "ok", "eligible": eligible, "ranked": ranked,
            "selected": ranked[:value["limit"]]}


def _candidates():
    # Exhaustive small signed score sequences, tie positions, thresholds and limits.
    for size in range(4):
        for scores in product((-1, 0, 1), repeat=size):
            for threshold, limit in product((-1, 0, 1, 2), (0, 1, 2, 4)):
                yield {"scores": list(scores), "threshold": threshold, "limit": limit}

    # Every ordering of distinct scores detects rank-vs-take stage inversions.
    for scores in permutations((-2, -1, 0, 1)):
        for threshold, limit in product((-1, 0), (1, 3, 8)):
            yield {"scores": list(scores), "threshold": threshold, "limit": limit}

    huge = 10**90
    long_scores = (
        list(range(-32, 33)),
        list(range(32, -33, -1)),
        [7] * 48,
        [((index * 17) % 13) - 6 for index in range(80)],
        [-huge, huge + 1, huge, -huge, huge + 1, 0, -1],
        [huge if index % 3 == 0 else -huge if index % 3 == 1 else 0
         for index in range(60)],
    )
    for scores in long_scores:
        for threshold, limit in product((-huge, 0, huge), (0, 1, 5, 100, huge)):
            yield {"scores": scores, "threshold": threshold, "limit": limit}

    yield {"scores": [4, 9, 9, -1, 7, 9], "threshold": 4, "limit": 3,
           "ignored": {"limit": -1}}
    yield {"scores": [-huge, 0, huge], "threshold": huge + 1, "limit": huge}
    yield {"scores": [], "threshold": -huge, "limit": huge}

    base = {"scores": [2, 1, 2], "threshold": 1, "limit": 2}
    for key in base:
        yield {name: value for name, value in base.items() if name != key}
    for key in ("threshold", "limit"):
        for wrong in (None, True, False, 1.0, "1", [], {}):
            yield {**base, key: wrong}
    for wrong in (None, True, False, 1, 1.0, "scores", {}):
        yield {**base, "scores": wrong}
    for wrong in (None, True, False, 1.0, "1", [], {}):
        yield {**base, "scores": [2, wrong, 1]}
    yield {**base, "limit": -1}
    yield {**base, "limit": -huge}
    yield from (None, False, True, [], 17, "ranked_selection", {})


def inputs():
    seen = set()
    for value in _candidates():
        key = json.dumps(value, sort_keys=True, separators=(",", ":"))
        if key not in seen:
            seen.add(key)
            yield value
