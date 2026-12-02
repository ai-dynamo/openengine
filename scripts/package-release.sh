#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

tag=${1:?expected a release tag}
bsr_commit=${2:?expected an immutable BSR commit}
./scripts/check-release-version.sh "$tag"
[[ $bsr_commit =~ ^[0-9a-f]{32}$ ]]
if [[ -n $(git status --porcelain) ]]; then
  echo "Start release packaging from a clean checkout." >&2
  exit 1
fi
# The registry assigns its immutable ID after the Git commit is tagged.
manifest=packages/rust/openengine/schema-release.json
metadata=$(jq --arg version "${tag#openengine-v}" --arg id "$bsr_commit" --arg tag "$tag" --arg sha "$(git rev-parse HEAD)" \
  '. + {crate_version: $version, schema_release: $id, schema_git_tag: $tag, schema_git_commit: $sha}' "$manifest")
printf '%s\n' "$metadata" > "$manifest"
cargo package --locked --allow-dirty --package openengine
