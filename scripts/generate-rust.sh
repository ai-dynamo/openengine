#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

manifest="${repository}/packages/rust/openengine/schema-release.json"
schema_commit=$(jq -er '.schema_git_commit | select(test("^[0-9a-f]{40}$"))' "${manifest}")
# The module document carries the wire revision of the proto files in this commit.
revision_at() {
  git -C "$repository" show "$1:proto/buf.md" |
    jq -Rse '[scan("`schema_revision = ([0-9]+)`")[] | tonumber] |
      if length == 1 and (.[0] >= 1 and .[0] <= 4294967295) then .[0]
      else error("expected one schema_revision declaration in proto/buf.md") end'
}

case "$#:${1:-}" in
  1:--release)
    schema_commit=$(git -C "$repository" rev-parse HEAD)
    ;;
  1:--refresh)
    head=$(git -C "$repository" rev-parse HEAD)
    changed_protos=$(git -C "$repository" diff --name-only "$schema_commit" "$head" -- ':(glob)proto/**/*.proto')
    previous_revision=$(revision_at "$schema_commit")
    current_revision=$(revision_at "$head")
    if [[ -n $changed_protos || $previous_revision != "$current_revision" ]]; then
      schema_commit=$head
    fi
    if ! git -C "$repository" merge-base --is-ancestor "$schema_commit" refs/remotes/origin/main; then
      echo "Schema commit $schema_commit must be on origin/main. Fetch main and prepare the release from the merged schema." >&2
      exit 1
    fi
    ;;
  0:) ;;
  *) echo "usage: $0 [--refresh|--release]" >&2; exit 2 ;;
esac
revision=$(revision_at "$schema_commit")
proto_root=$(mktemp -d)
trap 'rm -rf "${proto_root}"' EXIT
git -C "${repository}" archive "${schema_commit}:proto" | tar -x -C "${proto_root}"

cargo run \
  --locked \
  --manifest-path "${repository}/Cargo.toml" \
  --package openengine-rust-codegen \
  -- "${repository}" "${proto_root}"

metadata=$(jq -n --argjson revision "$revision" --arg sha "$schema_commit" \
  '{schema_revision: $revision, schema_git_commit: $sha}')
printf '%s\n' "$metadata" > "$manifest"
