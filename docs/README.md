<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine documentation

OpenEngine is a gRPC protocol between an inference engine and its callers. If
you are new to it, read [Why OpenEngine](motivation.md),
[Concepts](concepts.md), and [Getting started](getting-started.md) in that
order, then the guide for your side of the protocol. The reference pages are
for looking things up.

## Learn

- [Why OpenEngine](motivation.md): the integration problem, where the boundary
  sits, and what stays engine-specific.
- [Concepts](concepts.md): the services, engine roles and topologies, the life
  of a request, how failures are reported, and a glossary.
- [Getting started](getting-started.md): generate bindings, then run a toy
  engine and a client on your machine.

## Guides

- [Integrate a client](guides/client.md), for an application, an SDK, or a
  framework that calls an engine.
- [Implement an engine](guides/engine.md), a staged checklist for the engine
  adapter.
- [Disaggregated serving](guides/disaggregated-serving.md), for the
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
