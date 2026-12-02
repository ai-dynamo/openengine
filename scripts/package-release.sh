#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

if [[ -n $(git status --porcelain) ]]; then
  echo "Start release packaging from a clean checkout." >&2
  exit 1
fi
# Generate the bindings and release ID from the same checkout used to publish the schema.
./scripts/generate-rust.sh --release
tag=$(./scripts/check-release-version.sh)
manifest=packages/rust/openengine/schema-release.json
metadata=$(jq --arg tag "$tag" '. + {crate_version: ($tag | ltrimstr("openengine-v")), schema_git_tag: $tag, schema_release: .schema_git_commit}' "$manifest")
printf '%s\n' "$metadata" > "$manifest"
cargo package --locked --allow-dirty --package openengine
