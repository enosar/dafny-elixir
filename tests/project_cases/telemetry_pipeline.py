"""Independent integer calibration, stable filtering, and aggregate observations."""
from itertools import product

from .common import integer


def expected(value):
    keys = ("values", "offset", "scale", "threshold")
    if (not isinstance(value, dict) or any(key not in value for key in keys)
            or not isinstance(value["values"], list)
            or any(not integer(item) for item in value["values"])
            or any(not integer(value[key]) for key in keys[1:])
            or value["threshold"] < 0):
        return {"status": "error", "reason": "invalid_telemetry_pipeline"}

    calibrated = [(item + value["offset"]) * value["scale"] for item in value["values"]]
    kept = [item for item in calibrated if abs(item) >= value["threshold"]]
    return {
        "status": "ok",
        "calibrated": calibrated,
        "kept": kept,
        "summary": {
            "count": len(kept),
            "sum": sum(kept),
            "min": min(kept, default=0),
            "max": max(kept, default=0),
        },
    }


def inputs():
    for size in range(4):
        for values in product((-2, 0, 3), repeat=size):
            for offset, scale, threshold in product((-2, 0, 1), (-3, 0, 2), (0, 2, 5)):
                yield {"values": list(values), "offset": offset,
                       "scale": scale, "threshold": threshold}

    for size in (16, 64, 127):
        values = [((index * 7) % 19) - 9 for index in range(size)]
        for offset, scale in ((3, -5), (-7, 2), (0, 0)):
            for threshold in (0, 1, 15, 10**70):
                yield {"values": values, "offset": offset,
                       "scale": scale, "threshold": threshold}

    huge = 10**90 + 17
    for values in ([huge, -huge, 0, huge + 1, -huge - 1],
                   [huge, huge, -huge, -huge, 1, -1],
                   [2 * huge, huge, -huge, 0]):
        for offset, scale in ((0, -huge), (-huge, huge), (huge, -1)):
            for threshold in (0, huge, huge * huge):
                yield {"values": values, "offset": offset,
                       "scale": scale, "threshold": threshold}

    # Ordering and calibration-before-filtering witnesses outside the small grid.
    for values in ([-4, 1, -4, 3], [3, -4, 1, -4], [-3, -1, 0, 2, 5]):
        yield {"values": values, "offset": -1, "scale": -3, "threshold": 6}
    base = {"values": [1, -4, 2], "offset": 0, "scale": 1, "threshold": 2}
    yield {**base, "ignored": {"source": "sensor"}}
    for key in base:
        yield {field: item for field, item in base.items() if field != key}
    for key in ("offset", "scale", "threshold"):
        for bad in (None, True, False, 1.0, "1", [], {}):
            yield {**base, key: bad}
    yield {**base, "threshold": -1}
    for bad in (None, True, False, 1, "1,2", {}):
        yield {**base, "values": bad}
    for bad in (None, True, False, 1.0, "1", [], {}):
        yield {**base, "values": [1, bad, -2]}
    yield from (None, False, [], 17, "telemetry", {})
