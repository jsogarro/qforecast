"""Verify the q export in a test log with the pinned Python Prophet."""

import json
import struct
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from prophet.serialize import model_from_json


def check_export(payload: str) -> None:
    case = json.loads(payload)
    model = model_from_json(model_json=case["model"])
    for name, expected in case["bits"].items():
        actual = [struct.pack(">d", v).hex() for v in model.params[name].ravel()]
        np.testing.assert_array_equal(actual, expected, err_msg=name)
    future = pd.DataFrame(case["future"])
    future["ds"] = pd.to_datetime(future["ds"])
    model.uncertainty_samples = 0
    forecast = model.predict(df=future)
    np.testing.assert_array_equal(forecast["ds"], future["ds"])
    np.testing.assert_array_equal(list(forecast.columns[1:]), list(case["forecast"]))
    for name, values in case["forecast"].items():
        expected = [struct.unpack(">d", bytes.fromhex(v))[0] for v in values]
        np.testing.assert_allclose(forecast[name], expected, rtol=0, atol=1e-9, err_msg=name)


def main(path: Path) -> None:
    prefix = "PROPHET_EXPORT "
    exports = [line.removeprefix(prefix) for line in path.read_text().splitlines() if line.startswith(prefix)]
    if not exports:
        raise ValueError("Missing q Prophet export")
    for payload in exports:
        check_export(payload)
    sys.stdout.write(f"Prophet q to Python OK ({len(exports)} exports)\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
