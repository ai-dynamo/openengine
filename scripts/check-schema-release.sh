#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

schema_release=${1:?expected an immutable Buf commit}
[[ $schema_release =~ ^[0-9a-f]{32}$ ]]
cd "$(dirname "${BASH_SOURCE[0]}")/.."

exports=$(mktemp -d)
trap 'rm -rf "$exports"' EXIT
buf export . --all --exclude-imports --output "$exports/local"
buf export "buf.build/openengine/openengine:$schema_release" --all --exclude-imports --output "$exports/published"
diff -ru "$exports/local" "$exports/published"
