#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

tag=${1:?expected a release tag}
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
  labels=(--label "$tag")
  if [[ $(git rev-parse HEAD) == "$(git rev-parse origin/main)" ]]; then
    labels+=(--label main)
  fi
  buf push --source-control-url "$source_url" "${labels[@]}"
  commit=$(buf registry module label info "$module:$tag" --format json | jq -er '.commit')
fi
buf registry module commit info "$module:$commit" --format json |
  jq -e --arg url "$source_url" '.source_control_url == $url' >/dev/null || {
    echo "BSR label $tag does not identify $source_url" >&2
    exit 1
  }
./scripts/check-schema-release.sh "$commit"
echo "bsr_commit=$commit" >> "${GITHUB_OUTPUT:?}"
