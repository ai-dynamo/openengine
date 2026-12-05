<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Implement an engine

[Documentation](../README.md) / Guides / Implement an engine

This guide is for an engine that wants to serve OpenEngine. The work is an
adapter: a gRPC server in the engine process that maps OpenEngine messages to
the engine's existing request path. The engine keeps its scheduler, its
launch path, and its native APIs.

Read [Concepts](../concepts.md) first. Each checklist item links to the
reference page that states the rule. For a minimal runnable server, see the
toy engine in [Getting started](../getting-started.md#3-run-a-toy-engine). It
skips most of this checklist.

## Adopt in stages

An engine does not need the whole contract on the first day. Capability
fields tell a client what an engine supports, so a partial implementation is
valid when it reports itself correctly.

![The three stages of engine adoption](../assets/diagrams/engine-stages.svg)

## Stage 1: aggregated serving

### Serve the services

- [ ] Register `openengine.v1.Inference` and `openengine.v1.Control`.
- [ ] Register the standard `grpc.health.v1.Health` service with the
  OpenEngine services.
- [ ] Generate the bindings from every file in the schema directory at a
  known release. See [Versioning and compatibility](../versioning.md).

In Rust, the `openengine` crate provides the server traits
`inference_server::Inference` and `control_server::Control`.

### Report identity, capabilities, and load

- [ ] `GetServerInfo` sets `schema_revision`, `minimum_client_revision`, and
  `schema_release`. A zero revision is invalid.
- [ ] `GetServerInfo` sets `engine_role` to `ENGINE_ROLE_AGGREGATED` and
  reports `instance_id` and `supported_models`.
- [ ] `GetModelInfo` returns `NOT_FOUND` for a model that is not in
  `supported_models`.
- [ ] Leave a field unset when the engine cannot report it. Set an explicit
  zero or `false` only when that is the real value.
- [ ] Advertise a capability only when the engine implements the matching
  request option.
- [ ] `GetLoad` returns a point-in-time snapshot. Leave a load value unset
  when it is unavailable.
- [ ] An engine without LoRA support returns `FAILED_PRECONDITION` from
  `LoadLora`, `UnloadLora`, and `ListLoras`.

Reference: [Server identity](../api/server.md),
[Model identity and capabilities](../api/model.md),
[Field presence](../api.md#field-presence),
[Load reporting](../api/server.md#load-reporting),
[LoRA lifecycle](../api/lora.md).

### Implement Generate

- [ ] Validate the request and the engine role before acceptance. Return a
  non-OK gRPC status for a rejection.
- [ ] Reject an unsupported media modality or source encoding. Do not ignore
  it silently.
- [ ] Send `TokenOutput` with new tokens and new text only, and set
  `output_index` on it, including index zero.
- [ ] On success, send exactly one `GenerationFinished` for each requested
  output. Send nothing for that index afterward.
- [ ] Set `stop_match` when the finish reason is `STOP`.
- [ ] Set `usage` only on the final response.
- [ ] After acceptance, report an application failure as one terminal
  `EngineError` event, and close the stream with gRPC `OK`. The event replaces
  each `GenerationFinished` that is still outstanding.

Reference: [Generation](../api/generation.md), [Errors](../api/errors.md).

### Read the request metadata

- [ ] Return `INVALID_ARGUMENT` for a malformed numeric value or a repeated
  `openengine-` key.
- [ ] Accept `traceparent` and `tracestate` on every RPC, and propagate them
  on downstream RPCs.

Reference: [gRPC request metadata](../api.md#grpc-request-metadata).

### Report health

- [ ] Serve the named `liveness` and `readiness` services. The empty service
  name reports the same status as `readiness`.
- [ ] Keep health responsive during initialization and blocking operations.
- [ ] Implement `Control.Health` for detailed checks and the optional
  inference probe.

Reference: [Standard gRPC health](../api/lifecycle.md#standard-grpc-health).

### Support abort and shutdown

- [ ] `Abort` requires exactly one target. An unknown target returns
  `NOT_FOUND`, and a finished request returns `ALREADY_FINISHED` as a
  success.
- [ ] `Shutdown` checks `expected_instance_id` before it checks whether the
  engine is already stopping, and it leaves all state unchanged on a
  rejection.
- [ ] An engine without abort or shutdown support returns `UNIMPLEMENTED`
  for that RPC.

Reference: [Abort](../api/lifecycle.md#abort),
[Engine shutdown](../api/lifecycle.md#engine-shutdown).

## Stage 2: disaggregated serving

- [ ] Report `ENGINE_ROLE_PREFILL` or `ENGINE_ROLE_DECODE`, and reject a
  request that does not fit the role.
- [ ] A prefill engine ends a successful request with `PrefillReady`, which
  carries a `KvSessionRef`.
- [ ] A decode engine validates the session and the transfer backend before
  it generates.
- [ ] The engine owns the KV session lifetime and its cleanup on finish,
  abort, shutdown, timeout, and transfer failure.
- [ ] Describe the transfer connector in `ServerInfo.kv_connector`.
- [ ] Rank affinity: return `INVALID_ARGUMENT` when
  `openengine-target-dp-rank` and `KvSessionRef.dp_rank` both reach the engine
  and disagree.
- [ ] Publish KV events through `SubscribeKvEvents`, or advertise the
  engine-native sources through `GetKvEventSources`. Report a routable
  `host:port`, never a bind wildcard.

Reference: [Disaggregated serving and KV](../api/kv.md). The
[disaggregated serving guide](disaggregated-serving.md) shows the flow from
the client side.

## Stage 3: features as needed

| Feature | Advertise with | Implement | Reference |
| --- | --- | --- | --- |
| Logprobs | `generation.prompt_logprobs`, `generation.output_logprobs` | `ResponseOptions`, `TokenInfo` | [Generation](../api/generation.md) |
| Guided decoding | `generation.guided_decoding` | `GuidedDecoding` | [Generation](../api/generation.md) |
| LoRA | `supports_lora` | `LoadLora`, `UnloadLora`, `ListLoras`, `lora_name` | [LoRA lifecycle](../api/lora.md) |
| Multimodal input | `supports_multimodal` | `GenerateRequest.media` | [Generation](../api/generation.md) |
| Media encoding | `ENGINE_ROLE_ENCODER`, for an encoder-only engine | The `Encoder` service | [Media encoding](../api/encoding.md) |

An engine that implements `Encode` must also implement
`ReleaseEncodedMedia`. Read the ownership and settlement rules on the
encoding page before you start.

## Common mistakes

| Mistake | Rule |
| --- | --- |
| `TokenOutput.text` holds all text so far | Each event carries new text only. |
| `usage` is set on every event | Only the final response carries usage. |
| The stream ends with a non-OK status after `EngineError` | After acceptance, an application failure ends with gRPC `OK`. |
| An event follows `EngineError` | Nothing follows a terminal `EngineError`. |
| `output_index` is omitted for index zero | Output-scoped events always carry the index. |
| Unknown values are reported as zero | An unreported value is an absent field. |
| A KV event source reports `0.0.0.0` | `endpoint_addr` must be a routable address. |
| `Shutdown` runs for the wrong `instance_id` | A mismatch returns `FAILED_PRECONDITION` and changes nothing. |

## Extend without a schema change

`GenerateRequest.extra`, `ServerInfo.extra`, and `ModelInfo.extra` carry
engine-specific data that has no portable field. Use them to expose a native
knob early. A request must stay valid when `extra` is empty, and a client
must not need `extra` for correctness. When a parameter proves broadly
useful, propose a typed field. See [Contributing](../../CONTRIBUTING.md).
