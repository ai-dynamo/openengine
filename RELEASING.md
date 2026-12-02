<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Releasing OpenEngine

A signed `openengine-vX.Y.Z` tag on a commit in `main` publishes the schema to Buf and the Rust crate to crates.io. Use the same version for both. The workflow lives in `.github/workflows/rust-release.yml`, the filename authorized by crates.io Trusted Publishing.

## Prepare the release

1. Set the workspace package version in `Cargo.toml` and add release notes to [CHANGELOG.md](CHANGELOG.md).
2. Refresh `Cargo.lock` with `cargo metadata --format-version 1 > /dev/null`. Set `schema_git_commit` in `packages/rust/openengine/schema-release.json` to a merged OpenEngine commit containing the exact proto files to ship. Regenerate the bindings with `./scripts/generate-rust.sh` and review the changes to `Cargo.lock` and the generated files. If the wire revision changes, update `schema_revision` in `proto/buf.md` and `packages/rust/openengine/schema-release.json`.
3. Merge the release PR after review, Buf validation, Rust tests and package checks. Confirm release clearance before tagging.

## Publish

Check out the merged release commit. For version 0.2.1:

```bash
tag=openengine-v0.2.1
./scripts/check-release-version.sh "$tag"
git tag --sign "$tag" -m "OpenEngine 0.2.1"
git verify-tag "$tag"
```

Confirm the signer is a trusted release maintainer, then run `git push origin "$tag"`. The maintainer verifies the signature before pushing.

1. GitHub Actions checks the tag version and ancestry, regenerates the bindings, validates the schema and runs a Cargo publish dry run.
2. The workflow checks crates.io for the version, then creates or verifies the versioned Buf label. Use that label to find the release. Buf’s default label, `main`, advances only when the tagged commit is still the tip of Git `main`. It verifies the published proto files and embeds the immutable Buf ID and Git identity in the crate.
3. A DevOps reviewer approves the crates.io job in the GitHub `release` environment. The job reproduces the checked archive and publishes it using Trusted Publishing.

## Verify or retry

Run `buf registry module label info "buf.build/openengine/openengine:$tag"` to get the immutable Buf commit. The published crate's `schema-release.json` records that commit and the tagged Git SHA. Verify the version on [crates.io](https://crates.io/crates/openengine/versions). Release notes live in the tagged changelog.

If publication stops between registries, select **Re-run all jobs** for the same tag in Actions. This checks crates.io again if the upload succeeded before the runner timed out. An existing Buf label must point back to the same Git commit, and an existing crates.io version must match the rebuilt archive checksum. Investigate a mismatch before preparing a new version.
