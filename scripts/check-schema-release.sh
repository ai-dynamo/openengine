#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

if (( $# > 1 )); then
  echo "usage: $0 [immutable-bsr-commit]" >&2
  exit 2
fi

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
manifest="${repository}/packages/rust/openengine/schema-release.json"
schema_revision=$(jq -er '.schema_revision | numbers | select(. >= 1 and . <= 4294967295 and . == floor)' "$manifest")

check_revision() {
  local source=$1 declaration
  if ! declaration=$(grep -oE '`schema_revision = [0-9]+`') ||
     [[ ${declaration} != "\`schema_revision = ${schema_revision}\`" ]]; then
    echo "Expected schema revision ${schema_revision} in ${source}. Found: ${declaration:-no declaration}" >&2
    return 1
  fi
}

check_revision "proto/buf.md" < "${repository}/proto/buf.md"

if (( $# )); then
  schema_release=$1
  if [[ ! $schema_release =~ ^[0-9a-f]{32}$ ]]; then
    echo "Expected an immutable BSR commit, got: $schema_release" >&2
    exit 1
  fi
  exports=$(mktemp -d)
  trap 'rm -rf "$exports"' EXIT
  cd "$repository"
  buf export . --all --exclude-imports --output "$exports/local"
  buf export "buf.build/openengine/openengine:$schema_release" --all --exclude-imports --output "$exports/published"
  diff -ru "$exports/local" "$exports/published"
fi

echo "Verified OpenEngine schema revision ${schema_revision}."
