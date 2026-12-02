<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Releasing OpenEngine

Merging a reviewed workspace version increase into `main` starts the release. The versioned Git tag, Buf schema, and Rust crate all identify the squash-merge commit.

## Prepare the release

From a checkout of the merged schema, run the preparation command with the version you want to release:

```bash
./scripts/prepare-release.py 0.2.2
```

Add the release notes to [CHANGELOG.md](CHANGELOG.md), review the diff, and obtain release clearance before merging the PR. The command updates the workspace version, lockfile and generated bindings. It reuses the existing source pin when the proto files and wire revision still match.

## Publish

The [tag workflow](.github/workflows/release-tag.yml) signs `openengine-vX.Y.Z` with its GitHub Actions identity using Sigstore. An ordinary merge with the same version skips tagging. The workflow starts [publication](.github/workflows/rust-release.yml) on the tag so the existing crates.io approval and Trusted Publishing settings apply.

1. GitHub Actions verifies the tag signer, version and ancestry, regenerates the bindings, validates the schema and runs a Cargo publish dry run.
2. The workflow checks crates.io for the version, then creates or verifies the versioned Buf label. Use that label to find the release. Buf’s default label, `main`, advances only when the tagged commit is still the tip of Git `main`. It verifies the published proto files and embeds the immutable Buf ID and Git identity in the crate.
3. A DevOps reviewer approves the crates.io job in the GitHub `release` environment. The job reproduces the checked archive and publishes it using Trusted Publishing.

## Verify or retry

Set `tag` to the release tag and run `buf registry module label info "buf.build/openengine/openengine:$tag"` to get the immutable Buf commit. The published crate's `schema-release.json` records that commit and the tagged Git SHA. Verify the version on [crates.io](https://crates.io/crates/openengine/versions). Release notes live in the tagged changelog.

If tagging or dispatch fails, rerun the tag workflow for the original merge. It can reuse a tag pointing to that commit. If publication stops between registries, select **Re-run all jobs** for the same tag in Actions. This checks crates.io again if the upload succeeded before the runner timed out. An existing Buf label must point back to the same Git commit, and an existing crates.io version must match the rebuilt archive checksum. Investigate a mismatch before preparing a new version.
