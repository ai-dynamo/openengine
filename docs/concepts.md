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

Each side keeps its own work.

| The engine owns | A framework owns | OpenEngine carries |
| --- | --- | --- |
| Scheduling and batching | Discovery and routing | Requests and streamed results |
| Tokenization and detokenization | Admission and load balancing | Engine identity, limits, and capabilities |
| KV-cache allocation and transfer | Prefill and decode placement | Health, abort, and shutdown |
| Guided decoding, LoRA, logprobs | Health and cancellation policy | KV handoff and KV event data |

An application can call an engine directly with no framework. A framework
uses the same contract to coordinate many engines.
[Why OpenEngine](motivation.md) gives the full reasoning.

## The services

An engine exposes up to three OpenEngine services and the standard gRPC
health service.

| Service | Purpose | Who serves it |
| --- | --- | --- |
| `Inference` | The data plane. One RPC, `Generate`, which always streams. | Engines that generate |
| `Control` | Discovery, load, health, abort, shutdown, LoRA, and KV events. | Every engine |
| `Encoder` | Produces and releases encoded-media outputs. | Engines that encode media |
| `grpc.health.v1.Health` | Standard liveness and readiness probes. | Every engine |

The services can share one listener, or an operator can put them on separate
listeners with different access policies. The protocol is the same in both
cases. The [RPC index](api.md#rpc-index) lists every RPC.

## Engine roles and topologies

Generation has two phases. Prefill processes the prompt and builds the KV
cache, which is the attention state for the processed tokens. Decode generates
output tokens from that state. One engine can run both phases. Separate
engines can also run them, and then the KV state passes between them as a KV
session. The [glossary](#glossary) defines the other terms on this page.

Each engine has one role, which its startup configuration selects. The engine
reports the role in `ServerInfo.engine_role` and rejects a request that does
not fit the role.

| Role | Accepts | Returns |
| --- | --- | --- |
| `AGGREGATED` | A normal generation request | Tokens |
| `PREFILL` | A generation request, of which it runs the prefill phase only | A KV session that a decode engine can attach to |
| `DECODE` | A generation request that carries a KV session | Tokens |
| `ENCODER` | An `Encode` request | An encoded-media reference |

The roles combine into four topologies. In each diagram, a solid arrow is an
OpenEngine RPC. A dashed arrow is a transfer between engines, which the
engines own and OpenEngine does not define.

### Aggregated

One engine does everything.

![Aggregated topology](assets/diagrams/topology-aggregated.svg)

### P/D

Prefill and decode run in separate engines. The KV state moves between them.

![P/D topology](assets/diagrams/topology-pd.svg)

### E+PD

A separate encoder prepares the media. A combined worker runs prefill and
decode.

![E+PD topology](assets/diagrams/topology-e-pd.svg)

### E/P/D

The encoder, prefill, and decode all run in separate engines.

![E/P/D topology](assets/diagrams/topology-epd.svg)

[Disaggregated serving](guides/disaggregated-serving.md) explains the P/D,
E+PD, and E/P/D flows step by step.

## The life of a request

`Generate` is a server-streaming RPC. The engine first validates and admits
the request. That point is the acceptance boundary, and it decides how a
failure is reported.

![The life of a request, from validation to the terminal event](assets/diagrams/request-lifecycle.svg)

After acceptance, the engine sends events.

- `PromptOutput` arrives at most once, and only when the client asked for
  prompt token information.
- `TokenOutput` carries new tokens and new text for one output. It is never
  cumulative.
- A terminal event ends the stream: `GenerationFinished` for each output,
  `PrefillReady` for a prefill request, or `EngineError`.
- `Usage` is set only on the final response.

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
needs no copy of the engine's launch configuration.

| RPC | Answers | Kind of data |
| --- | --- | --- |
| `GetServerInfo` | Which engine is this, which role, which schema revision, what capacity? | Identity and configured capacity |
| `GetModelInfo` | What are the limits and features of this model? | Effective limits and capabilities |
| `GetLoad` | How busy is the engine now? | A point-in-time snapshot |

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
