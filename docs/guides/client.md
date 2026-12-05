<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Integrate a client

[Documentation](../README.md) / Guides / Integrate a client

This guide is for an application, an SDK, or a framework that calls an
OpenEngine server. The sections follow the order in which a client does its
work. It assumes that you have read [Concepts](../concepts.md);
[Getting started](../getting-started.md) has a runnable example.

## Connect and check compatibility

Call `Control.GetServerInfo` before you send work. The package name stays
`openengine.v1` when the contract changes, so the revision and release fields
in `ServerInfo` are the compatibility signal.

![The three compatibility checks that a client makes after GetServerInfo](../assets/diagrams/compatibility-check.svg)

`ServerInfo` also carries values that the client needs later. `engine_role`
decides which requests the engine accepts; see
[Engine roles](../api/server.md#engine-roles). `instance_id` identifies this
engine lifetime, and `Shutdown` needs it. `supported_models` lists the names
that `GetModelInfo` accepts. For `Generate`, send
`ModelInfo.served_model_name` or an alias. `capacity` and `parallelism` give
the configured ceilings and the topology for routing decisions, and
`kv_connector` describes the KV transfer connector for disaggregated serving.

[Server identity](../api/server.md) defines these fields, and
[Versioning and compatibility](../versioning.md) explains the checks.

## Read the model capabilities

Call `Control.GetModelInfo` for each model that you use; an unknown model
returns the gRPC status `NOT_FOUND`. Check a capability before you set the
matching request option.

| Before you set | Check in `ModelInfo` |
| --- | --- |
| `GenerateRequest.prompt` | `supports_text_input` |
| `GenerateRequest.token_ids` | `supports_token_ids_input` |
| `GenerateRequest.media` | `supports_multimodal` |
| `GenerateRequest.lora_name` | `supports_lora` |
| `GenerateRequest.guided` | `generation.guided_decoding` and its `modes` |
| `ResponseOptions.return_prompt_logprobs`, `prompt_candidates` | `generation.prompt_logprobs` |
| `ResponseOptions.return_output_logprobs`, `output_candidates` | `generation.output_logprobs` |
| `SamplingParams.num_sequences` | `generation.max_num_sequences` |
| `StoppingOptions.include_stop_in_output` | `generation.supports_stop_in_output` |
| `KvOptions.cache_salt` | `generation.supports_cache_salt` |
| `KvOptions.bypass_prefix_cache` | `generation.supports_prefix_cache_bypass` |
| The `openengine-priority` metadata key | `generation.supports_priority` |
| Prompt length and `StoppingOptions.max_tokens` | `max_context_length`, `max_output_tokens` |

A reported value has three states, and a client must keep them apart. An
absent field or submessage means that the engine cannot report the value. A
present `false` or zero means that the engine reported "no" or zero. A present
`true` or nonzero value reports support or a limit.
[Model identity and capabilities](../api/model.md) and the
[conventions](../api.md#conventions) have the rules.

## Send a generation request

A `GenerateRequest` needs a `request_id` that no other active request at the
endpoint uses, a `model`, and either `prompt` or `token_ids`. The option
groups `sampling`, `stopping`, `response`, and `guided` are optional. Leave an
optional scalar unset to get the engine default.

Set `media`, `lora_name`, `kv.cache_salt`, and `kv.bypass_prefix_cache` only
when the model advertises them. The two handoff fields have no capability
field: set `kv.session` for a `DECODE` engine, and set `encoded_media` only
for an encoder and consumer pair that you tested. Do not set both in one
request. [Disaggregated serving](disaggregated-serving.md) covers these
fields. `extra` is engine-specific, and an engine may ignore it, so never
depend on it for correctness.

Routing, admission, and tracing context goes in gRPC request metadata, not in
the message.

| Metadata key | Use |
| --- | --- |
| `openengine-routing-key` | Consistent hashing or tenancy |
| `openengine-target-dp-rank` | A requested data-parallel rank |
| `openengine-priority` | Admission priority, only when the model advertises it |
| `traceparent`, `tracestate` | W3C Trace Context, on every RPC |

Send at most one value for each `openengine-` key.
[Generation](../api/generation.md) defines the request, and
[gRPC request metadata](../api.md#grpc-request-metadata) defines the keys.

## Read the stream

`Generate` always streams. Handle each response by its `event` field.

| Event | Scope | What to do |
| --- | --- | --- |
| `PromptOutput` | The request | Read the prompt token records. It arrives at most once. |
| `TokenOutput` | One `output_index` | Append the new tokens and the new text. They are not cumulative. |
| `GenerationFinished` | One `output_index` | Mark that output complete. Other outputs can continue. |
| `PrefillReady` | The request | Keep the `KvSessionRef` for the decode engine. The stream is complete. |
| `EngineError` | The request | Stop. Every output has ended, and no event follows. |

When `num_sequences` is greater than one, route each `TokenOutput` by its
`output_index`; the stream ends after the last `GenerationFinished`. Read
`usage` from the final response only, where it covers every output in the
request.
[Stream events and termination](../api/generation.md#stream-events-and-termination)
has the ordering rules.

## Handle failures

Check both transports, because a stream that closes with gRPC `OK` can still
have failed with an `EngineError` event.

A non-OK gRPC status with no response event means that the engine rejected the
request before acceptance. A non-OK status can also arrive with or without
earlier events when the transport or the gRPC framework fails; the engine does
not synthesize an `EngineError` for that. In both cases, use the gRPC status
code. An `EngineError` event followed by gRPC `OK` means that an accepted
request failed. Use its `code` and `message`, and read `retryable` before you
retry.

`retryable` states whether the unchanged operation can succeed on retry. One
case needs more care: a request that consumed an encoded-media reference must
not be retried with the same reference. See
[Disaggregated serving](disaggregated-serving.md#add-a-separate-encoder).

If you see an enum value that your bindings do not know, treat it as the
`UNSPECIFIED` value of that enum and not as an error.
[Errors](../api/errors.md) lists the codes.

## Cancel work

Call `Control.Abort` with exactly one target. A `request_id` cancels one
active `Generate` or `Encode` request, a `kv_session` cancels the work for one
KV session, and `all_requests {}` cancels every active request at the
endpoint.

`ABORT_STATUS_ALREADY_FINISHED` is a successful result. An unknown target
returns `NOT_FOUND`, and an engine without abort support returns
`UNIMPLEMENTED`. Abort asks the engine to stop, but it does not prove that
the GPU work or a transfer has completed. See
[Abort](../api/lifecycle.md#abort).

## Watch health and load

Use the standard `grpc.health.v1.Health` service for routing decisions. Watch
the `readiness` service, and treat `NOT_SERVING`, an unknown status, a stream
failure, and a stream closure as unavailable. After an engine becomes
unavailable, check its health and its identity again before you route to it.
`Control.Health` adds detailed checks and an inference probe when you need
them. Its result can lead or lag the standard health status.

Use `Control.GetLoad` for routing and admission. It returns a point-in-time
snapshot in which an absent value means "unavailable" and a present zero
means "measured as zero".
[Health, abort, and shutdown](../api/lifecycle.md) and
[Load reporting](../api/server.md#load-reporting) have the details.

## Other features

The remaining features have their own pages:
[LoRA adapters](../api/lora.md),
[prefill and decode on separate engines](disaggregated-serving.md),
[KV-aware routing](../api/kv.md#kv-connector-and-kv-events),
[a separate media encoder](../api/encoding.md), and
[engine shutdown](../api/lifecycle.md#engine-shutdown).
