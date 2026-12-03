# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Check documented schema pins against their published Buf labels."""

import json
import re
import subprocess
from pathlib import Path


def table_value(readme, field):
    values = re.findall(rf"(?m)^\| {re.escape(field)} \| \[?`([^`]+)`", readme)
    if len(values) != 1:
        raise SystemExit(f"README.md: expected one {field!r} row in the release table")
    return values[0]


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    readme = (root / "README.md").read_text()
    pin = table_value(readme, "Immutable BSR commit")
    tag = table_value(readme, "Git tag")
    module = "buf.build/openengine/openengine"
    label = subprocess.check_output(
        ["buf", "registry", "module", "label", "info", f"{module}:{tag}", "--format", "json"],
        text=True,
    )
    if json.loads(label)["commit"] != pin:
        raise SystemExit(f"README.md: {tag} does not resolve to {pin} on Buf")
    example_pins = re.findall(r"(?m)^buf generate buf\.build/openengine/openengine:(\S+)\s*$", readme)
    if example_pins != [pin]:
        raise SystemExit(f"README.md: the Buf example must use {pin}")
