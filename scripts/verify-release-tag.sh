#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

tag=${1:?expected a release tag}
ref="refs/tags/$tag"
sha=$(git rev-parse HEAD)
if [[ $(git rev-parse "$ref^{commit}") != "$sha" || $(git for-each-ref --format='%(tag)' "$ref") != "$tag" ]]; then
  echo "Expected annotated tag $tag on $sha." >&2
  exit 1
fi
"$RUNNER_TEMP/gitsign" verify-tag "$tag" \
  --certificate-identity "https://github.com/$GITHUB_REPOSITORY/.github/workflows/release-tag.yml@refs/heads/main" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-github-workflow-sha "$sha" \
  --certificate-github-workflow-trigger push
