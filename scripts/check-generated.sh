#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

"${repository}/scripts/generate-rust.sh"

if [[ -n $(git -C "${repository}" status --porcelain --untracked-files=all -- \
  packages/rust/openengine/src/generated) ]]; then
  git -C "${repository}" diff -- \
    packages/rust/openengine/src/generated
  git -C "${repository}" status --short -- \
    packages/rust/openengine/src/generated
  echo "Generated bindings are out of date. Run the generation scripts and commit the result." >&2
  exit 1
fi

if ! cmp -s "${repository}/NOTICE" "${repository}/packages/rust/openengine/NOTICE"; then
  echo "packages/rust/openengine/NOTICE must match the root NOTICE." >&2
  exit 1
fi
