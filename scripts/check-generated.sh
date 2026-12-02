#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

pin=$(jq -er '.schema_git_commit' "${repository}/packages/rust/openengine/schema-release.json")
if ! git -C "$repository" merge-base --is-ancestor "$pin" refs/remotes/origin/main; then
  echo "The checked-in schema pin $pin must be on origin/main." >&2
  exit 1
fi
"${repository}/scripts/generate-rust.sh" "$@"

generated=(packages/rust/openengine/src/generated packages/rust/openengine/schema-release.json)
if [[ -n $(git -C "$repository" status --porcelain --untracked-files=all -- "${generated[@]}") ]]; then
  git -C "$repository" diff -- "${generated[@]}"
  git -C "$repository" status --short -- "${generated[@]}"
  echo "Rust bindings or schema metadata are stale. Run ./scripts/generate-rust.sh $* and commit the result." >&2
  exit 1
fi

if ! cmp -s "${repository}/NOTICE" "${repository}/packages/rust/openengine/NOTICE"; then
  echo "packages/rust/openengine/NOTICE must match the root NOTICE." >&2
  exit 1
fi
