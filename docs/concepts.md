<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Concepts

[Documentation](README.md) / Concepts

This page explains the ideas behind OpenEngine and links each one to the
reference page that states the rule. If this page and the
[API reference](api.md) disagree, the reference is correct.

## The boundary

OpenEngine is the contract at one boundary: the gRPC endpoint in front of an
inference engine. An adapter inside the engine process serves the contract
and maps each message to the engine's own request path.

![The services that an OpenEngine server exposes to its callers](assets/diagrams/service-boundary.svg)

The engine keeps the work it already does: scheduling and batching,
tokenization, KV-cache allocation and transfer, and features such as guided
decoding, LoRA, and logprobs. A framework that coordinates many engines keeps
discovery and routing, admission and load balancing, prefill and decode
placement, and its health and cancellation policy. OpenEngine carries what
has to cross between the two: requests and streamed results; the engine's
identity, limits, and capabilities; health, abort, and shutdown; and the KV
handoff and KV event data.

An application can also call an engine directly, with no framework in
between, and it uses the same contract.
[Why OpenEngine](motivation.md) gives the reasoning behind the boundary.

## The services

An engine exposes up to three OpenEngine services next to the standard gRPC
health service. `Inference` is the data plane, served by engines that
generate. It has one RPC, `Generate`, which always streams. `Control` covers
discovery, load, health, abort, shutdown, LoRA, and KV events, and every
engine serves it. `Encoder` is optional: an engine that encodes media serves
it to produce and release encoded-media outputs. Every engine also serves
`grpc.health.v1.Health` for the standard liveness and readiness probes.

The services can share one listener, or an operator can put them on separate
listeners with different access policies; the protocol is the same either
way. The [RPC index](api.md#rpc-index) lists every RPC.

## Engine roles and topologies

Generation has two phases. Prefill processes the prompt and builds the KV
cache, which is the attention state for the processed tokens, and decode
generates output tokens from that state. One engine can run both phases, or
separate engines can run one each, in which case the KV state passes between
them as a KV session. The [glossary](#glossary) defines the other terms on
this page.

Each engine has one role, selected by its startup configuration. The engine
reports the role in `ServerInfo.engine_role` and rejects a request that does
not fit it.

| Role | Accepts | Returns |
| --- | --- | --- |
| `AGGREGATED` | A normal generation request | Tokens |
| `PREFILL` | A generation request, of which it runs the prefill phase only | A KV session that a decode engine can attach to |
| `DECODE` | A generation request that carries a KV session | Tokens |
| `ENCODER` | An `Encode` request | An encoded-media reference |

The roles combine into the topologies below. In each diagram, a solid arrow
is an OpenEngine RPC, and a dashed arrow is a transfer between engines, which
the engines own and OpenEngine does not define.

In an aggregated deployment, one engine does everything.

![Aggregated topology](assets/diagrams/topology-aggregated.svg)

In P/D, prefill and decode run in separate engines, and the KV state moves
between them.

![P/D topology](assets/diagrams/topology-pd.svg)

In E+PD, a separate encoder prepares the media, and a combined worker runs
prefill and decode.

![E+PD topology](assets/diagrams/topology-e-pd.svg)

In E/P/D, the encoder, prefill, and decode each run in their own engine.

![E/P/D topology](assets/diagrams/topology-epd.svg)

[Disaggregated serving](guides/disaggregated-serving.md) walks through the
P/D, E+PD, and E/P/D flows.

## The life of a request

`Generate` is a server-streaming RPC. The engine first validates and admits
the request. That point is the acceptance boundary, and it decides how a
failure is reported.

![The life of a request, from validation to the terminal event](assets/diagrams/request-lifecycle.svg)

After acceptance, the engine sends events. `PromptOutput` arrives at most
once, and only when the client asked for prompt token information. Each
`TokenOutput` carries the new tokens and the new text for one output, never
the cumulative text. A terminal event ends the stream: `GenerationFinished`
for each output, `PrefillReady` for a prefill request, or `EngineError`.
`Usage` is set only on the final response.
[Generation](api/generation.md#stream-events-and-termination) has the exact
ordering rules.

## How failures are reported

Each failure is reported through exactly one transport, and the phase of the
request decides which one.

| When the failure happens | What the client sees |
| --- | --- |
| Before the request is accepted | A non-OK gRPC status and no event |
| After a streaming request is accepted | One terminal `EngineError` event, then gRPC `OK` |
| In the transport or the gRPC framework | A non-OK gRPC status |

A unary RPC has no accepted stream phase, so it always fails with a gRPC
status. [Errors](api/errors.md) has the codes and the rules.

## Discovery before use

A client asks the engine for its identity, limits, and load over RPC, so it
needs no copy of the engine's launch configuration. `GetServerInfo` returns
identity and configured capacity: which engine this is, its role, and its
schema revision. `GetModelInfo` returns the effective limits and capabilities
of one model. `GetLoad` returns a point-in-time snapshot of how busy the
engine is.

Many reported fields are `optional`. An absent field means that the engine
cannot report the value, so do not read it as `false` or zero. A present zero
or `false` is a reported value, and a client must not replace it with its own
default. See [Conventions](api.md#conventions) for the exact rules.

## Identifiers

| Identifier | Where | Meaning |
| --- | --- | --- |
| `request_id` | `GenerateRequest`, `EncodeRequest` | Names one active request at an endpoint. `Abort` uses it. |
| `instance_id` | `ServerInfo`, `LoadInfo` | Names one engine lifetime. `Shutdown` requires it. |
| `model` | Request messages | `GetModelInfo` takes a name from `ServerInfo.supported_models`. Generation takes `ModelInfo.served_model_name` or an alias. |
| `KvSessionRef` | `PrefillReady`, `GenerateRequest.kv.session` | The handoff from a prefill engine to a decode engine. |
| `EncodedMediaRef` | `EncodeResponse`, `GenerateRequest.encoded_media` | An engine-owned encoded output that one consumer can claim. |
| `schema_revision` | `ServerInfo` | The contract revision that the server implements. |
| `schema_release` | `ServerInfo` | The Git commit of the schema that the server was built from. |

[Versioning and compatibility](versioning.md) explains the last two rows.

## What OpenEngine does not define

The contract stops at the endpoint. Scheduler internals, batching policy,
the KV-transfer implementation, native request dictionaries, and native HTTP
or gRPC APIs stay engine-specific. An engine can keep its native APIs next to
OpenEngine. See [What stays engine-specific](motivation.md#what-stays-engine-specific).

## Glossary

| Term | Meaning |
| --- | --- |
| Adapter | The code in an engine that serves OpenEngine and maps it to the native request path. |
| Aggregated | One engine runs both prefill and decode for a request. |
| BSR | The Buf Schema Registry, which distributes the schema as a module. |
| Data-parallel (DP) rank | The index of one data-parallel replica inside an engine. A KV session has affinity to one rank. |
| Decode | The phase that generates output tokens from existing KV state. |
| Disaggregated serving | Prefill, decode, or encoding run in separate engines. |
| E+PD | A topology with a separate encoder and one combined worker that runs prefill and decode. |
| E/P/D | A topology with separate encoder, prefill, and decode engines. |
| Encoded-media reference | An opaque handle to an encoder output. The tensor data stays outside the message. |
| Framework | A system that routes requests across many engines, such as Dynamo. |
| KV cache | The attention key and value state that an engine keeps for processed tokens. |
| KV handoff | The transfer of KV state from a prefill engine to a decode engine. |
| LoRA | A low-rank adapter that an engine loads on top of a base model. |
| Prefill | The phase that processes the prompt and builds KV state. |
| Schema release | The Git commit of the exact schema that a server or a binding was built from. |
| Schema revision | The integer contract revision that a server implements. It is `1` today. |

Next: [Getting started](getting-started.md)
