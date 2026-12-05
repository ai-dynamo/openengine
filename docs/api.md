<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine API v1

[Documentation](README.md) / API reference

This is the human-readable reference for the
[`openengine.v1` schema](../proto/openengine/v1/). The proto package is the
source of truth.

If you are new to OpenEngine, read [Concepts](concepts.md) first. This
reference states the rules, and the [guides](README.md#guides) show how the
RPCs fit together.

## Reference pages

Each schema file has one matching page, so a change to a `.proto` file has one
page to update.

| Page | Schema file | Covers |
| --- | --- | --- |
| [Server, capacity, roles, and load](api/server.md) | [`server.proto`](../proto/openengine/v1/server.proto) | `ServerInfo`, deployment capacity, parallelism, engine roles, `LoadInfo` |
| [Model identity and capabilities](api/model.md) | [`model.proto`](../proto/openengine/v1/model.proto) | `ModelInfo` and the capabilities a client checks before it sends a request |
| [Generation](api/generation.md) | [`generation.proto`](../proto/openengine/v1/generation.proto) | `GenerateRequest`, sampling, stopping, guided decoding, media inputs, streamed events, usage |
| [Media encoding](api/encoding.md) | [`encoding.proto`](../proto/openengine/v1/encoding.proto), [`encoded_media.proto`](../proto/openengine/v1/encoded_media.proto) | `Encode`, encoded-media references, release, and transfer settlement |
| [Disaggregated serving and KV](api/kv.md) | [`kv.proto`](../proto/openengine/v1/kv.proto) | KV session handoff, connector discovery, KV event streams |
| [LoRA lifecycle](api/lora.md) | [`lora.proto`](../proto/openengine/v1/lora.proto) | Loading, unloading, and listing adapters |
| [Health, abort, and shutdown](api/lifecycle.md) | [`lifecycle.proto`](../proto/openengine/v1/lifecycle.proto) | Standard gRPC health, `Control.Health`, `Abort`, `Shutdown` |
| [Errors](api/errors.md) | [`error.proto`](../proto/openengine/v1/error.proto) | `EngineError`, error codes, and which transport carries a failure |

[`openengine.proto`](../proto/openengine/v1/openengine.proto) holds the service
declarations and the request metadata keys. This page covers it in the
[RPC index](#rpc-index), the [service overview](#service-overview), and
[gRPC request metadata](#grpc-request-metadata).

## RPC index

| RPC | Kind | Purpose | Reference |
| --- | --- | --- | --- |
| `Inference.Generate` | Server streaming | Generate tokens, or run prefill and return a KV session | [Generation](api/generation.md) |
| `Encoder.Encode` | Unary | Produce an engine-owned encoded-media reference | [Media encoding](api/encoding.md) |
| `Encoder.ReleaseEncodedMedia` | Unary | Release an encoded-media reference at its producer | [Media encoding](api/encoding.md#cancellation-release-and-transfer-settlement) |
| `Control.GetServerInfo` | Unary | Engine identity, role, schema revision, capacity, KV connector | [Server](api/server.md) |
| `Control.GetModelInfo` | Unary | Limits and capabilities of one served model | [Model](api/model.md) |
| `Control.GetLoad` | Unary | Point-in-time load snapshot for routing and admission | [Server](api/server.md#load-reporting) |
| `Control.Health` | Unary | Detailed health checks and an optional inference probe | [Lifecycle](api/lifecycle.md#controlhealth) |
| `Control.Abort` | Unary | Cancel one request, one KV session, or every request | [Lifecycle](api/lifecycle.md#abort) |
| `Control.Shutdown` | Unary | Stop the serving group of one engine lifetime | [Lifecycle](api/lifecycle.md#engine-shutdown) |
| `Control.LoadLora` | Unary | Load a LoRA adapter | [LoRA](api/lora.md) |
| `Control.UnloadLora` | Unary | Unload a LoRA adapter | [LoRA](api/lora.md) |
| `Control.ListLoras` | Unary | List loaded LoRA adapters | [LoRA](api/lora.md) |
| `Control.GetKvEventSources` | Unary | Discover engine-native KV event sources | [KV](api/kv.md#kv-connector-and-kv-events) |
| `Control.SubscribeKvEvents` | Server streaming | Stream typed KV cache events | [KV](api/kv.md#kv-connector-and-kv-events) |
| `grpc.health.v1.Health` | Standard | Liveness and readiness probes and watches | [Lifecycle](api/lifecycle.md#standard-grpc-health) |

## Service overview

```protobuf
syntax = "proto3";

package openengine.v1;

import "google/protobuf/struct.proto";

service Inference {
  // Core inference path.
  rpc Generate(GenerateRequest) returns (stream GenerateResponse);
}

service Encoder {
  rpc Encode(EncodeRequest) returns (EncodeResponse);
  rpc ReleaseEncodedMedia(ReleaseEncodedMediaRequest) returns (ReleaseEncodedMediaResponse);
}

service Control {
  // Runtime metadata and scheduling state.
  rpc GetServerInfo(GetServerInfoRequest) returns (ServerInfo);
  rpc GetModelInfo(GetModelInfoRequest) returns (ModelInfo);
  rpc GetLoad(GetLoadRequest) returns (LoadInfo);

  // Health and lifecycle.
  rpc Health(HealthRequest) returns (HealthResponse);
  rpc Abort(AbortRequest) returns (AbortResponse);
  rpc Shutdown(ShutdownRequest) returns (ShutdownResponse);

  // LoRA lifecycle.
  rpc LoadLora(LoadLoraRequest) returns (LoadLoraResponse);
  rpc UnloadLora(UnloadLoraRequest) returns (UnloadLoraResponse);
  rpc ListLoras(ListLorasRequest) returns (ListLorasResponse);

  // Disaggregated serving / KV transfer. Connector info: ServerInfo.kv_connector.
  rpc GetKvEventSources(GetKvEventSourcesRequest) returns (GetKvEventSourcesResponse);
  rpc SubscribeKvEvents(SubscribeKvEventsRequest) returns (stream SubscribeKvEventsResponse);
}
```

`Inference` is the generation data plane. `Encoder` is an optional service for
producing and releasing encoded-media outputs. Engines that do not implement
media encoding need not register it. `Control` is the discovery, lifecycle, and
coordination control plane; its existing `Abort` RPC also cancels active Encode
requests. Implementations may expose these services on the same listener, or
isolate them on separate listeners and access policies without
changing the protocol contract.

## Conventions

These rules apply across the package. Each rule states its own scope.

### Field presence

Discovery response scalars use proto3 `optional` presence. An absent value means
the engine cannot report the value; an explicitly present zero or `false` is a
reported value and must not be replaced with a client default.

### Enum growth

Enums grow by appending values. A client encountering an unrecognized enum value
MUST treat it as the enum's UNSPECIFIED/zero case (or ignore the item), never as
an error.

### Durations and timestamps

Durations and timestamps use explicit integer units (fields suffixed `_ms` /
`_unix_nanos`) rather than `google.protobuf.Duration`/`Timestamp`, for compact,
language-neutral encoding.

### Errors

A failure has exactly one transport, chosen by when and where it happens. See
[Errors](api/errors.md).

## gRPC request metadata

Routing, admission, and tracing context belongs in
[gRPC request metadata](https://grpc.io/docs/guides/metadata/) rather than
protobuf request payloads. OpenEngine defines these lowercase ASCII keys:

| Key | Value | Scope |
| --- | --- | --- |
| `openengine-routing-key` | Opaque non-empty ASCII routing key | Consistent hashing, tenancy, or other application routing |
| `openengine-target-dp-rank` | Base-10 `uint32` | Requested data-parallel routing target |
| `openengine-priority` | Base-10 `int32` | Admission priority; higher values have higher priority |
| `traceparent` | W3C Trace Context value | Portable distributed-trace parent |
| `tracestate` | W3C Trace Context value | Vendor-specific trace state associated with `traceparent` |

The `openengine-` prefix is reserved for this protocol. Clients send at most one
value for each OpenEngine key; malformed numeric values or repeated OpenEngine
keys return gRPC `INVALID_ARGUMENT`. Application-specific metadata may use other
gRPC metadata keys without adding fields to inference messages.

`openengine-target-dp-rank` is a routing instruction, not KV state. When a
request carries a `KvSessionRef`, its `dp_rank` is the authoritative KV-affinity
value. If both values reach the engine and disagree, the engine returns
`INVALID_ARGUMENT`. The priority key is used only when the selected model and
task advertise priority support.

All RPCs accept `traceparent` and `tracestate` and propagate them on downstream
RPCs according to [W3C Trace Context](https://www.w3.org/TR/trace-context/).
Routing and admission keys apply to `Inference.Generate` and `Encoder.Encode`.
