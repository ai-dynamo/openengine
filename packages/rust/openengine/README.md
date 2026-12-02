<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine Rust bindings

The `openengine` crate is experimental.

Generated Prost messages and Tonic client/server bindings for the
[`openengine.v1`](https://buf.build/openengine/openengine)
protocol. Once the bindings are published, add the crate with Cargo.

```bash
cargo add openengine
```

```rust
use openengine::v1::{control_client::ControlClient, inference_client::InferenceClient};
```

The crate contains generated Rust source and a protobuf descriptor set.
Consumer builds do not run `protoc`.

The packaged `schema-release.json` records the exact Git tag, Git commit, and immutable Buf commit used for this version.

[Release notes](../../../CHANGELOG.md)
