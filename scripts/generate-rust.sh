#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

cargo run \
  --locked \
  --manifest-path "${repository}/Cargo.toml" \
  --package openengine-rust-codegen \
  -- "${repository}" "${repository}/proto"
