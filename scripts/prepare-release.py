#!/usr/bin/env python3
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Prepare a release in the working tree. Tagging is a separate step."""

import argparse
import os
import re
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("version", help="next crate version, e.g. 0.2.2")
version = parser.parse_args().version
if not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version):
    parser.error("expected MAJOR.MINOR.PATCH")

os.chdir(Path(__file__).resolve().parents[1])
if subprocess.check_output(["git", "status", "--porcelain", "--", "proto"]):
    parser.error("commit schema changes before preparing a release")
manifest = Path("Cargo.toml")
original = manifest.read_text()
lines = original.splitlines(keepends=True)
table = ""
for index, line in enumerate(lines):
    if line.startswith("["):
        table = line.strip()
    elif table == "[workspace.package]" and line.startswith("version = "):
        lines[index] = f'version = "{version}"\n'
        break
else:
    parser.error("missing [workspace.package] version in Cargo.toml")

subprocess.run(["./scripts/generate-rust.sh", "--refresh"], check=True)
manifest.write_text("".join(lines))
try:
    subprocess.run(["cargo", "update", "--workspace"], check=True)
except BaseException:
    manifest.write_text(original)
    raise
print(f"Prepared openengine-v{version}. Add release notes to CHANGELOG.md and review the diff.")
