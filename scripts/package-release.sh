#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

bsr_commit=${1:?expected an immutable BSR commit}
if [[ $# != 1 ]]; then
  echo "usage: $0 <immutable-bsr-commit>" >&2
  exit 2
fi
[[ $bsr_commit =~ ^[0-9a-f]{32}$ ]]
if [[ -n $(git status --porcelain) ]]; then
  echo "Start release packaging from a clean checkout." >&2
  exit 1
fi
# The registry assigns its immutable ID after the Git commit is tagged.
version=$(cargo metadata --no-deps --format-version 1 | jq -er '.packages[] | select(.name == "openengine") | .version')
manifest=packages/rust/openengine/schema-release.json
metadata=$(jq --arg version "$version" --arg id "$bsr_commit" --arg tag "openengine-v$version" --arg sha "$(git rev-parse HEAD)" \
  '. + {crate_version: $version, schema_release: $id, schema_git_tag: $tag, schema_git_commit: $sha}' "$manifest")
printf '%s\n' "$metadata" > "$manifest"
cargo package --locked --allow-dirty --package openengine
