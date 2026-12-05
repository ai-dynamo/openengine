<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine documentation

OpenEngine is a gRPC protocol between an inference engine and its callers.
These pages explain the protocol, show how to use it, and define its rules.

## Start here

| I want to | Read |
| --- | --- |
| Understand the problem and the boundary | [Why OpenEngine](motivation.md) |
| Learn the model: services, roles, requests, failures | [Concepts](concepts.md) |
| Run a toy engine and a client on my machine | [Getting started](getting-started.md) |
| Call an engine from an application or a framework | [Integrate a client](guides/client.md) |
| Put OpenEngine in front of my engine | [Implement an engine](guides/engine.md) |
| Split prefill, decode, or encoding across engines | [Disaggregated serving](guides/disaggregated-serving.md) |
| Look up an RPC, a field, or a rule | [API reference](api.md) |
| Pin a release or check compatibility | [Versioning and compatibility](versioning.md) |
| Change the protocol or these pages | [Contributing](../CONTRIBUTING.md) |

## How the pages fit together

Read from left to right the first time. Later, go straight to the guide or
the reference page that you need.

![Reading order of the documentation pages](assets/diagrams/docs-map.svg)

## Learn

- [Why OpenEngine](motivation.md) describes the problem, the boundary, and what
  stays engine-specific.
- [Concepts](concepts.md) gives the mental model: services, engine roles, the
  life of a request, failures, and a glossary.
- [Getting started](getting-started.md) generates bindings and runs a toy
  engine and a client on your machine.

## Guides

- [Integrate a client](guides/client.md) covers discovery, generation, stream
  handling, failures, cancellation, health, and load.
- [Implement an engine](guides/engine.md) is a staged checklist for an engine
  adapter.
- [Disaggregated serving](guides/disaggregated-serving.md) covers the
  prefill/decode handoff, KV events, and separate encoders.

## Reference

- [API reference](api.md) holds the RPC index, the conventions, and the
  request metadata. Each schema file has one matching page:
  - [Server, capacity, roles, and load](api/server.md)
  - [Model identity and capabilities](api/model.md)
  - [Generation](api/generation.md)
  - [Media encoding](api/encoding.md)
  - [Disaggregated serving and KV](api/kv.md)
  - [LoRA lifecycle](api/lora.md)
  - [Health, abort, and shutdown](api/lifecycle.md)
  - [Errors](api/errors.md)
- [Versioning and compatibility](versioning.md) explains the schema revision,
  the schema release, and the release tags.
- The [canonical schema](../proto/openengine/v1/) is the source of truth. The
  reference pages describe it.

## Project

- [Contributing](../CONTRIBUTING.md) and the [release process](../RELEASING.md)
- [Compliance checks](compliance.md) and [SPDX headers](spdx.md)
- [Security policy](../SECURITY.md)
- [Rust crate release notes](../CHANGELOG.md)
