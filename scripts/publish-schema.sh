#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

tag=${1:?expected a release tag}
: "${BUF_TOKEN:?Set RELEASE_BUF_TOKEN in the GitHub release environment}"
module=buf.build/openengine/openengine
source_url="https://github.com/ai-dynamo/openengine/commit/$(git rev-parse HEAD)"
# List labels so a network or authentication failure cannot look like an absent tag.
page=()
while true; do
  labels=$(buf registry module label list "$module" --archive-status all --format json "${page[@]}")
  commit=$(jq -r --arg tag "$tag" '.labels[]? | select(.name == $tag) | .commit' <<< "$labels")
  next=$(jq -r '.next_page // empty' <<< "$labels")
  [[ -n $commit ]] && break
  [[ -z $next ]] && break
  page=(--page-token "$next")
done
if [[ -z $commit ]]; then
  if [[ -n ${EXISTING_CRATE_CHECKSUM:-} ]]; then
    echo "The crate already exists but Buf has no $tag label. Check the release before retrying." >&2
    exit 1
  fi
  # A new label alone gets a new commit, including for a Rust-only patch.
  buf push --source-control-url "$source_url" --label "$tag"
  commit=$(buf registry module label info "$module:$tag" --format json | jq -er '.commit')
fi
buf registry module commit info "$module:$commit" --format json |
  jq -e --arg url "$source_url" '.source_control_url == $url' >/dev/null || {
    echo "BSR label $tag does not identify $source_url" >&2
    exit 1
  }
./scripts/check-schema-release.sh "$commit"
echo "bsr_commit=$commit" >> "${GITHUB_OUTPUT:?}"
