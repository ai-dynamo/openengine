<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Releasing OpenEngine

Merging a reviewed workspace version increase into `main` starts the release. The signed Git tag identifies the merge commit used for the Rust crate and for optional Buf publication.

## Prepare the release

Fetch `origin/main` and start a release branch from the merged schema. The preparation command and release CI check that the selected schema commit is in the history of `origin/main`.

```bash
./scripts/prepare-release.py 0.2.2
```

Add the release notes to [CHANGELOG.md](CHANGELOG.md), review the diff, and obtain release clearance before merging the PR. The command updates the workspace version, lockfile and generated bindings. It reuses the existing source pin when the proto files and wire revision still match.

## Publish

The [tag workflow](.github/workflows/release-tag.yml) signs `openengine-vX.Y.Z` with its GitHub Actions identity using Sigstore. An ordinary merge with the same version skips tagging. The workflow starts [publication](.github/workflows/rust-release.yml) on the signed tag.

GitHub Actions verifies the tag signer, version and ancestry. Two independent jobs then use the GitHub `release` environment. Its reviewer settings apply to both jobs.

- **crates.io.** CI generates the bindings from the tagged source, embeds the full Git commit as `SCHEMA_RELEASE`, and publishes through Trusted Publishing. If that crate version already exists, the workflow verifies its checksum.
- **Buf.** Set `RELEASE_BUF_TOKEN` in the `release` environment to enable schema publication. Without the token, the job logs a notice and skips its registry steps. When configured, it checks compatibility against the published schema baseline, validates the schema, publishes or verifies the versioned label, and updates the Buf default label if the tag still points to the tip of Git `main`.

The crate can publish even when the Buf token is missing or the Buf registry is unavailable. When migrating the Buf credential, retire the repository-level `BUF_TOKEN` after the previous workflow is retired.

## Verify or retry

Compare the crate’s `schema-release.json` with `git rev-parse "openengine-vX.Y.Z^{commit}"`. The crate’s `SCHEMA_RELEASE` is the same Git SHA. Release notes live in the tagged changelog.

For a failed job, choose **Re-run failed jobs** in Actions. To publish to Buf later after adding its token, dispatch the release workflow on the original tag. A retry checks the crate archive checksum and verifies the Buf label’s source link and schema bytes before reusing existing publications. If signing or dispatch failed, rerun the tag workflow for the original merge.

After publishing a new Buf schema, update the baseline in the **Validate schema** step of the Buf publication job to the Git commit used for that release.
