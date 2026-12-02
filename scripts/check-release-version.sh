#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
crate_version=$(
  cargo metadata \
    --manifest-path "${repository}/Cargo.toml" \
    --no-deps \
    --format-version 1 \
    | jq --raw-output '.packages[] | select(.name == "openengine") | .version'
)

if [[ ! $crate_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Expected a MAJOR.MINOR.PATCH crate version, got: $crate_version" >&2
  exit 1
fi
tag="openengine-v${crate_version}"
if (( $# > 1 )) || [[ $# == 1 && $1 != "$tag" ]]; then
  echo "Expected release tag: $tag" >&2
  exit 1
fi
echo "$tag"
