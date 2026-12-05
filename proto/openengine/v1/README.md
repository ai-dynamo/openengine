<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine v1 schema

This directory is the canonical `openengine.v1` wire contract. All proto files
share the same package and together define the API.

The [Buf module document](../../buf.md) lists the current wire revision and minimum client revision. Starting with 0.2.1, published servers advertise the tagged OpenEngine Git commit in `ServerInfo.schema_release`. Older servers can report a Buf module commit. Buf consumers can look up a published label in the [Buf Schema Registry](https://buf.build/openengine/openengine) to pin their dependency.

Each file has a matching page in the [API reference](../../../docs/api.md).
Update the page in the same change as the file.

| File | Area | Reference page |
| --- | --- | --- |
| [`openengine.proto`](openengine.proto) | `Inference`, `Encoder`, and `Control` service declarations | [API overview](../../../docs/api.md) |
| [`server.proto`](server.proto) | Server identity, deployment capacity, engine roles, parallelism, and load | [Server](../../../docs/api/server.md) |
| [`model.proto`](model.proto) | Model metadata and inference capabilities | [Model](../../../docs/api/model.md) |
| [`generation.proto`](generation.proto) | Generation inputs, requests, parameters, streamed events, and usage | [Generation](../../../docs/api/generation.md) |
| [`encoding.proto`](encoding.proto) | Media encoding requests, responses, and output release | [Media encoding](../../../docs/api/encoding.md) |
| [`encoded_media.proto`](encoded_media.proto) | Engine-owned encoded-media references | [Media encoding](../../../docs/api/encoding.md) |
| [`lora.proto`](lora.proto) | LoRA adapter lifecycle | [LoRA](../../../docs/api/lora.md) |
| [`kv.proto`](kv.proto) | KV sessions, connector discovery, and cache events | [KV](../../../docs/api/kv.md) |
| [`lifecycle.proto`](lifecycle.proto) | Health, abort, and shutdown operations | [Lifecycle](../../../docs/api/lifecycle.md) |
| [`error.proto`](error.proto) | Terminal errors for accepted streaming requests | [Errors](../../../docs/api/errors.md) |

Generate bindings from every `.proto` file in this directory. Compiling only
`openengine.proto` does not generate bindings for its imported message files.

The [`openengine` Rust crate](../../../packages/rust/openengine/) targets the published schema identified in its release manifest. The generation entry point is [`scripts/generate-rust.sh`](../../../scripts/generate-rust.sh).
