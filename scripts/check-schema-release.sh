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
schema_commit=$(git -C "$repository" rev-parse HEAD)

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
  archive=$(mktemp)
  local_protos="${archive}.local"
  published_protos="${archive}.published"
  trap 'rm -f "${archive}" "${local_protos}" "${published_protos}"' EXIT
  curl \
    --silent \
    --show-error \
    --fail \
    --retry 3 \
    "https://buf.build/openengine/openengine/archive/${schema_release}.tar.gz" \
    --output "${archive}"

  tar -xOzf "${archive}" buf.md | check_revision "BSR commit ${schema_release}"

  git -C "${repository}" ls-tree -r --name-only "${schema_commit}:proto" \
    | sed -n '/\.proto$/p' \
    | sort \
    > "${local_protos}"
  tar -tzf "${archive}" \
    | sed -n '/\.proto$/p' \
    | sort \
    > "${published_protos}"

  if [[ ! -s ${local_protos} ]] || ! cmp -s "${local_protos}" "${published_protos}"; then
    echo "Local proto files:" >&2
    cat "${local_protos}" >&2
    echo "Published proto files:" >&2
    cat "${published_protos}" >&2
    exit 1
  fi

  while IFS= read -r proto; do
    published_blob=$(tar -xOzf "${archive}" "${proto}" | git -C "${repository}" hash-object --stdin)
    pinned_blob=$(git -C "${repository}" rev-parse "${schema_commit}:proto/${proto}")
    if [[ ${published_blob} != "${pinned_blob}" ]]; then
      echo "Published schema differs from the packaged schema: ${proto}" >&2
      exit 1
    fi
  done < "${local_protos}"
fi

echo "Verified OpenEngine schema revision ${schema_revision}."
