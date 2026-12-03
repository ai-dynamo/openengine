<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Changelog

All notable changes to the generated OpenEngine Rust crate are documented here.

## 0.2.2

### Changed

- The packaged `LICENSE` opens with the NVIDIA copyright line. No API or dependency changes from 0.2.1, which was tagged but not published.

## 0.2.1

### Added

- First Rust bindings release for the current `openengine.v1` services, including encoder-output handoff and engine shutdown.
- The published crate reports the signed release tag’s Git commit in `SCHEMA_RELEASE`. The same tag can publish the schema to Buf independently.

## 0.1.0

### Added

- Generated `openengine` Prost messages and Tonic client/server bindings.
- Reproducible Rust code generation, package CI, and tag-driven crates.io releases.
