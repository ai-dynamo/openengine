<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Integrate a client

[Documentation](../README.md) / Guides / Integrate a client

This guide is for an application, an SDK, or a framework that calls an
OpenEngine server. The steps follow the order in which a client does its
work, and each one links to the reference page that states the rule.

Read [Concepts](../concepts.md) first. For a runnable example, see
[Getting started](../getting-started.md).

![The seven steps of a client integration](../assets/diagrams/client-steps.svg)

## 1. Connect and check compatibility

Call `Control.GetServerInfo` before you send work. The package name stays
`openengine.v1` when the contract changes, so the revision and release fields
in `ServerInfo` are the compatibility signal.

![The three compatibility checks that a client makes after GetServerInfo](../assets/diagrams/compatibility-check.svg)

Keep these values from `ServerInfo`:

| Field | Use |
| --- | --- |
| `engine_role` | Decides which requests the engine accepts. See [Engine roles](../api/server.md#engine-roles). |
| `instance_id` | Identifies this engine lifetime. `Shutdown` needs it. |
| `supported_models` | The names that `GetModelInfo` accepts. For `Generate`, send `ModelInfo.served_model_name` or an alias. |
| `capacity`, `parallelism` | Configured ceilings and topology for routing decisions. |
| `kv_connector` | The KV transfer connector, for disaggregated serving. |

Reference: [Server identity](../api/server.md),
[Versioning and compatibility](../versioning.md).

## 2. Read the model capabilities

Call `Control.GetModelInfo` for each model that you use. An unknown model
returns the gRPC status `NOT_FOUND`.

Check a capability before you set the matching request option.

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

Three states are possible for a reported value. Do not merge them.

| What the engine sent | Meaning |
| --- | --- |
| The field or submessage is absent | The engine cannot report the value. |
| The field is present and is `false` or zero | The engine reported "no" or zero. |
| The field is present and is `true` or nonzero | The engine reported support or a limit. |

Reference: [Model identity and capabilities](../api/model.md),
[Conventions](../api.md#conventions).

## 3. Send a generation request

Build a `GenerateRequest` with these parts:

| Part | Fields | Notes |
| --- | --- | --- |
| Identity | `request_id`, `model` | Give each active request at an endpoint its own `request_id`. |
| Input | `prompt` or `token_ids` | One of the two. |
| Options | `sampling`, `stopping`, `response`, `guided` | Leave an optional scalar unset to get the engine default. |
| Extensions | `media`, `lora_name`, `kv.cache_salt`, `kv.bypass_prefix_cache` | Use only what the model advertises. See step 2. |
| Handoffs | `kv.session`, `encoded_media` | No capability field exists for these. Set `kv.session` for a `DECODE` engine. Set `encoded_media` only for an encoder and consumer pair that you tested. Do not set both. See [Disaggregated serving](disaggregated-serving.md). |
| Escape hatch | `extra` | Engine-specific. An engine may ignore it, so never depend on it for correctness. |

Routing, admission, and tracing context goes in gRPC request metadata, not in
the message.

| Metadata key | Use |
| --- | --- |
| `openengine-routing-key` | Consistent hashing or tenancy |
| `openengine-target-dp-rank` | A requested data-parallel rank |
| `openengine-priority` | Admission priority, only when the model advertises it |
| `traceparent`, `tracestate` | W3C Trace Context, on every RPC |

Send at most one value for each `openengine-` key.

Reference: [Generation](../api/generation.md),
[gRPC request metadata](../api.md#grpc-request-metadata).

## 4. Read the stream

`Generate` always streams. Handle each response by its `event` field.

| Event | Scope | What to do |
| --- | --- | --- |
| `PromptOutput` | The request | Read the prompt token records. It arrives at most once. |
| `TokenOutput` | One `output_index` | Append the new tokens and the new text. They are not cumulative. |
| `GenerationFinished` | One `output_index` | Mark that output complete. Other outputs can continue. |
| `PrefillReady` | The request | Keep the `KvSessionRef` for the decode engine. The stream is complete. |
| `EngineError` | The request | Stop. Every output has ended, and no event follows. |

Two more rules apply:

- When `num_sequences` is greater than one, route each `TokenOutput` by its
  `output_index`. The stream ends after the last `GenerationFinished`.
- Read `usage` from the final response only. It covers every output in the
  request.

Reference: [Stream events and termination](../api/generation.md#stream-events-and-termination).

## 5. Handle failures

Check both transports. A stream that closes with gRPC `OK` can still have
failed with an `EngineError` event.

| What the client sees | Meaning | What to do |
| --- | --- | --- |
| A non-OK gRPC status and no response event | The engine rejected the request before acceptance. | Use the gRPC status code. |
| A non-OK gRPC status, with or without earlier events | The transport or the gRPC framework failed. The engine does not synthesize an `EngineError`. | Use the gRPC status code. |
| An `EngineError` event, then gRPC `OK` | An accepted request failed. | Use `code` and `message`. Read `retryable` before you retry. |

`retryable` states whether the unchanged operation can succeed on retry. One
case needs more care: a request that consumed an encoded-media reference must
not be retried with the same reference. See
[Disaggregated serving](disaggregated-serving.md#add-a-separate-encoder).

If you see an enum value that your bindings do not know, treat it as the
`UNSPECIFIED` value of that enum and not as an error.

Reference: [Errors](../api/errors.md).

## 6. Cancel work

Call `Control.Abort` with exactly one target.

| Target | Cancels |
| --- | --- |
| `request_id` | One active `Generate` or `Encode` request |
| `kv_session` | The work for one KV session |
| `all_requests {}` | Every active request at the endpoint |

`ABORT_STATUS_ALREADY_FINISHED` is a successful result. An unknown target
returns `NOT_FOUND`, and an engine without abort support returns
`UNIMPLEMENTED`. Abort asks the engine to stop, but it does not prove that
the GPU work or a transfer has completed.

Reference: [Abort](../api/lifecycle.md#abort).

## 7. Watch health and load

Use the standard `grpc.health.v1.Health` service for routing decisions.

- Watch the `readiness` service. Treat `NOT_SERVING`, an unknown status, a
  stream failure, and a stream closure as unavailable.
- After an engine becomes unavailable, check its health and its identity
  again before you route to it.
- Use `Control.Health` when you need the detailed checks or an inference
  probe. Its result can lead or lag the standard health status.

Use `Control.GetLoad` for routing and admission. It returns a point-in-time
snapshot. An absent load value means "unavailable", and a present zero means
"measured as zero".

Reference: [Health, abort, and shutdown](../api/lifecycle.md),
[Load reporting](../api/server.md#load-reporting).

## Optional features

| Feature | Start here |
| --- | --- |
| LoRA adapters | [LoRA lifecycle](../api/lora.md) |
| Prefill and decode on separate engines | [Disaggregated serving](disaggregated-serving.md) |
| KV-aware routing | [KV connector and KV events](../api/kv.md#kv-connector-and-kv-events) |
| A separate media encoder | [Media encoding](../api/encoding.md) |
| Engine shutdown | [Engine shutdown](../api/lifecycle.md#engine-shutdown) |

## Checklist

- [ ] Reject a server whose revision or release is outside the tested range.
- [ ] Check a capability before you set the matching option.
- [ ] Keep "absent" separate from `false` and zero.
- [ ] Route stream events by `output_index`.
- [ ] Check for an `EngineError` event and for a non-OK gRPC status.
- [ ] Read `usage` only from the final response.
- [ ] Treat an unknown enum value as `UNSPECIFIED`.
- [ ] Propagate `traceparent` and `tracestate`.
