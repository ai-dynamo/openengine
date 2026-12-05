<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

<p align="center">
  <img src="docs/assets/logo.png" alt="OpenEngine" width="360">
</p>

<p align="center">
  <strong>OpenEngine is a vendor-neutral gRPC protocol for coordinating inference engines and distributed frameworks.</strong>
</p>

<p align="center">
  <a href="https://github.com/ai-dynamo/openengine/actions/workflows/buf.yml"><img alt="Buf CI" src="https://github.com/ai-dynamo/openengine/actions/workflows/buf.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/ai-dynamo/openengine/tags">Release tags</a>
  <a href="LICENSE"><img alt="Apache 2.0 License" src="https://img.shields.io/github/license/ai-dynamo/openengine?color=blue"></a>
  <a href="#project-status"><img alt="Status: Experimental" src="https://img.shields.io/badge/status-experimental-f59e0b"></a>
  <a href="https://protobuf.dev/"><img alt="Schema: Protocol Buffers" src="https://img.shields.io/badge/schema-Protobuf-6f42c1"></a>
</p>

<p align="center">
  <a href="docs/README.md">Documentation</a>
  · <a href="docs/getting-started.md">Getting started</a>
  · <a href="docs/concepts.md">Concepts</a>
  · <a href="docs/api.md">API reference</a>
  · <a href="proto/openengine/v1/">Schema</a>
  · <a href="CONTRIBUTING.md">Contributing</a>
</p>

> [!IMPORTANT]
> OpenEngine is experimental. The contract is being refined before its first engine implementations and may make direct breaking changes while it remains at schema revision `1`.

## Table of contents

- [Overview](#overview)
- [Why OpenEngine](#why-openengine)
- [Architecture](#architecture)
- [Capabilities](#capabilities)
- [Getting started](#getting-started)
- [Documentation](#documentation)
- [Release identifiers](#release-identifiers)
- [Consume from Buf](#consume-from-buf)
- [Rust crate](#rust-crate)
- [Project status](#project-status)
- [Contributing](#contributing)
- [Security](#security)
- [License](#license)
- [Related projects and tools](#related-projects-and-tools)

## Overview

OpenEngine defines a runtime boundary around an inference engine. An engine
exposes the `openengine.v1.Inference` and `openengine.v1.Control` services.
Applications can call the inference service directly, while distributed
frameworks use both services to coordinate engine workers. Engines that produce
encoded-media outputs also expose the optional `openengine.v1.Encoder` service.

Both paths use generated clients and the same typed contract without sharing a
process, Python environment, dependency tree, or private control API.

## Why OpenEngine

Inference engines expose different runtime APIs. Direct users need
engine-specific clients, while every engine-framework pair needs a custom
adapter that tends to copy launch flags, import engine internals, or depend on
scheduler implementation details.

| Without a shared contract                           | With OpenEngine                                     |
| --------------------------------------------------- | --------------------------------------------------- |
| Engine-specific clients and framework integrations  | One generated protocol contract                     |
| Configuration duplicated into sidecars              | Engine capabilities discovered over RPC             |
| Engine upgrades coupled to framework code           | Engine-native execution behind a common endpoint    |
| Ad hoc cancellation and failure behavior            | Explicit lifecycle and terminal error semantics     |
| Backend-specific KV handoff shapes                  | Typed sessions with backend-specific extension data |

Read [Why OpenEngine](docs/motivation.md) for the full motivation, boundary, and
adoption model.

## Architecture

![OpenEngine architecture: clients and frameworks call an engine adapter over openengine.v1 gRPC, and the adapter drives the native engine](docs/assets/diagrams/architecture.svg)

The adapter maps OpenEngine messages onto the engine's existing request path. A
direct client can use the generation and control APIs without a framework. In a
distributed deployment, the framework uses the same contract for discovery,
routing, lifecycle, and KV coordination. Native engine APIs can continue to
exist alongside OpenEngine.

## Capabilities

The canonical schema is organized by domain under
[`proto/openengine/v1/`](proto/openengine/v1/), with the service definition in
[`openengine.proto`](proto/openengine/v1/openengine.proto). Each area links to
its reference page.

| Area | What the contract provides | Reference |
| --- | --- | --- |
| Portable generation | Text or token input, sampling, stopping, transport priorities, multiple sequences, and deterministic seeds | [Generation](docs/api/generation.md) |
| Structured output | JSON Schema, JSON object, regex, EBNF grammar, structural tags, and fixed choices | [Generation](docs/api/generation.md) |
| Token information | Prompt and output logprobs, ranks, candidate-token selection, per-token records, and streamed text deltas | [Generation](docs/api/generation.md) |
| Discovery | Server identity, deployment capacity, model limits, topology, parsers, and inference capabilities | [Server](docs/api/server.md), [Model](docs/api/model.md) |
| Lifecycle | Health checks, targeted or global abort, and identity-fenced engine shutdown | [Lifecycle](docs/api/lifecycle.md) |
| Disaggregated serving | Encoder and prefill/decode roles, media-output references, KV handoff, decode-context topology, connector discovery, and cache controls | [KV](docs/api/kv.md), [Media encoding](docs/api/encoding.md) |
| KV-aware routing | Typed KV event streams plus discovery of engine-native event sources | [KV](docs/api/kv.md#kv-connector-and-kv-events) |
| Model extensions | Multimodal inputs and LoRA adapter lifecycle | [Generation](docs/api/generation.md), [LoRA](docs/api/lora.md) |
| Observability | Point-in-time load snapshots | [Load reporting](docs/api/server.md#load-reporting) |
| Errors | One failure transport for each phase of a request | [Errors](docs/api/errors.md) |

## Getting started

[Getting started](docs/getting-started.md) takes you from a clone to a working
call. You generate bindings, run a toy engine, and call it from a client. It
needs only Git and Python.

To use a published release in your own project, see
[Consume from Buf](#consume-from-buf) or the [Rust crate](#rust-crate).

## Documentation

| I want to | Read |
| --- | --- |
| Understand the problem and the boundary | [Why OpenEngine](docs/motivation.md) |
| Learn the model: services, roles, requests, failures | [Concepts](docs/concepts.md) |
| Run a toy engine and a client on my machine | [Getting started](docs/getting-started.md) |
| Call an engine from an application or a framework | [Integrate a client](docs/guides/client.md) |
| Put OpenEngine in front of my engine | [Implement an engine](docs/guides/engine.md) |
| Split prefill, decode, or encoding across engines | [Disaggregated serving](docs/guides/disaggregated-serving.md) |
| Look up an RPC, a field, or a rule | [API reference](docs/api.md) |
| Pin a release or check compatibility | [Release identifiers](#release-identifiers), [Versioning and compatibility](docs/versioning.md) |

The [documentation index](docs/README.md) lists every page.

## Release identifiers

Starting with 0.2.1, merging a reviewed version bump creates one signed Git tag, `openengine-vX.Y.Z`, for the Buf schema and Rust crate. The crate publishes from the tagged commit. When Buf publishing is configured, the same tag also publishes the schema independently. Earlier schema-only releases used `vX.Y.Z`. The table shows a published schema pin you can use today.

| Artifact | Release identifier |
| --- | --- |
| Protobuf package | `openengine.v1` |
| Schema revision | `1` |
| Git tag | [`v0.2.0`](https://github.com/ai-dynamo/openengine/tree/v0.2.0) |
| Git commit | [`475dcf2e332c4f9975dcdf7f65838cbabd5acc31`](https://github.com/ai-dynamo/openengine/commit/475dcf2e332c4f9975dcdf7f65838cbabd5acc31) |
| BSR module | [`buf.build/openengine/openengine`](https://buf.build/openengine/openengine) |
| Immutable BSR commit | `b7001e32713d4b8abc70d49dd1be6113` |

Use the immutable BSR commit when pinning a Buf dependency. Resolve other release labels with `buf registry module label info buf.build/openengine/openengine:<tag>`.

## Consume from Buf

OpenEngine is distributed as the [`buf.build/openengine/openengine`](https://buf.build/openengine/openengine) module. Consumers can use [BSR-generated SDKs](https://buf.build/docs/bsr/generated-sdks/) or generate bindings with their own version-pinned plugins. The Rust bindings are described below.

Generate bindings for v0.2.0 from the immutable module input with the consumer's language-specific `buf.gen.yaml`:

```bash
buf generate buf.build/openengine/openengine:b7001e32713d4b8abc70d49dd1be6113
```

Consumers that import OpenEngine from their own Protobuf module may instead declare it in `buf.yaml`; commit the resulting `buf.lock` so builds resolve the same content. Keep generator plugins version-pinned in `buf.gen.yaml`.

The [Buf module document](proto/buf.md) lists the wire revision and minimum client revision. Starting with 0.2.1, published servers advertise the tagged OpenEngine Git commit in `ServerInfo.schema_release`. Older servers can report a Buf module commit.

See [Versioning and compatibility](docs/versioning.md) for what each identifier names, and [`RELEASING.md`](RELEASING.md) for BSR publication.

## Rust crate

The `openengine` crate provides generated Prost messages and Tonic client/server bindings for `openengine.v1`. Add it to your project with Cargo.

```bash
cargo add openengine
```

```rust
use openengine::v1::{control_client::ControlClient, inference_client::InferenceClient};
```

The crate contains checked-in generated source and a complete protobuf descriptor set. Consumer builds do not run Buf or `protoc`. On crates.io, `SCHEMA_RELEASE` is the full Git commit identified by the signed release tag. Git and vendored Git builds expose the pinned OpenEngine source commit.

[Getting started](docs/getting-started.md#6-use-the-rust-crate) has a client example. See also the [Rust crate release notes](CHANGELOG.md).

## Project status

OpenEngine is experimental. The current focus is making the contract coherent across inference engines before implementations depend on it. Expect direct schema refinement during this phase.

The intended adoption path is incremental:

1. Aggregated generation, discovery, health, and abort.
2. Prefill/decode roles, KV handoff, rank affinity, and KV event integration.
3. Logprobs, guided decoding, LoRA, and multimodal input as needed.

[Implement an engine](docs/guides/engine.md) turns these stages into a checklist.

Have an engine or distributed framework use case that the contract does not
represent? Start a
[design discussion or issue](https://github.com/ai-dynamo/openengine/issues).

## Contributing

Issues, API-design feedback, and focused pull requests are welcome. Read
[`CONTRIBUTING.md`](CONTRIBUTING.md) before submitting changes.

All commits must include a Developer Certificate of Origin signoff:

```bash
git commit --signoff -m "docs: describe the change"
```

Install [Buf](https://buf.build/docs/cli/installation/) and run the Buf
checks before you open a protocol change:

```bash
buf format --diff --exit-code
buf build
buf lint
```

Keep each file in [`proto/openengine/v1/`](proto/openengine/v1/) synchronized
with its page in the [API reference](docs/api.md). Regenerate and commit the
Rust bindings when the crate adopts a new published schema.

## Security

Do not report security vulnerabilities through a public issue. Follow the
instructions in [`SECURITY.md`](SECURITY.md) to contact NVIDIA PSIRT.

## License

OpenEngine is licensed under the
[Apache License 2.0](LICENSE).

## Related projects and tools

- [gRPC](https://grpc.io/) is the RPC transport used by OpenEngine.
- [Protocol Buffers](https://protobuf.dev/) is the schema and binding format.
- [Buf](https://buf.build/) provides schema formatting, linting, and
  compatibility tooling.
