#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

cd "${RUNNER_TEMP:?}"
curl --fail --silent --show-error --location --retry 3 \
  https://github.com/sigstore/gitsign/releases/download/v0.18.0/gitsign_0.18.0_linux_amd64 --output gitsign
echo '2bc625472a08fea3bb6a57982c7d8b4978d1032251d305ceef3bf2ded0ca4483  gitsign' | sha256sum --check
chmod +x gitsign
