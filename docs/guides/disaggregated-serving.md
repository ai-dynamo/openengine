<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Disaggregated serving

[Documentation](../README.md) / Guides / Disaggregated serving

In disaggregated serving, separate engines run the phases of one request. A
prefill engine processes the prompt and builds KV state. A decode engine
attaches to that state and generates tokens. An optional encoder engine
prepares media inputs first.

OpenEngine makes the handoffs between these engines explicit. The engines
still own the transfers. This guide shows each flow from the side of the
client or framework that coordinates the engines.

Read [Concepts](../concepts.md#engine-roles-and-topologies) for the four
topologies.

## What the client does and what the engines do

| The client or framework | The engines |
| --- | --- |
| Selects a prefill engine and a decode engine | Validate that each request fits the engine role |
| Sends the request to each engine in order | Move KV state and media outputs between themselves |
| Forwards each handoff reference unchanged | Own the lifetime and cleanup of that state |
| Releases an encoded-media reference that it cannot deliver | Settle a transfer before they free its memory |

## Split prefill and decode

![The prefill and decode flow with the KV session handoff](../assets/diagrams/kv-handoff.svg)

1. Before the flow in the diagram, call `GetServerInfo` on each engine. Check
   `ServerInfo.engine_role`, and read `ServerInfo.kv_connector` for the
   transfer backend and its protocols.
2. Send the `GenerateRequest` to the prefill engine. A successful prefill
   stream ends with `PrefillReady`. No `GenerationFinished` follows.
3. Copy the `KvSessionRef` from `PrefillReady` into `kv.session` of the
   request for the decode engine.
4. Read tokens from the decode engine as you do for an aggregated engine.

Remember these rules:

| Rule | Why |
| --- | --- |
| Forward the `KvSessionRef` unchanged, including `attributes_struct`. | It holds engine-specific transfer and rendezvous data. |
| `KvSessionRef.dp_rank` is the authoritative KV affinity. | The `openengine-target-dp-rank` metadata key is only a routing instruction. If both reach the engine and disagree, the engine returns `INVALID_ARGUMENT`. |
| An accepted prefill that fails ends with one `EngineError`. A rejected prefill returns a non-OK gRPC status. | In both cases, there is no KV session to hand to the decode engine. |
| The engines own the KV session lifetime. | The client does not free KV state. |

To cancel, call `Control.Abort` with the `request_id` or the `kv_session` at
the engine that serves the work.

Reference: [KV session handoff](../api/kv.md#kv-session-handoff),
[Abort](../api/lifecycle.md#abort).

## Route with KV events

A router that knows which engine holds which KV blocks can send a request to
the engine that already cached its prefix. An engine can expose its KV
events in two ways.

![How to find the KV events of an engine](../assets/diagrams/kv-event-sources.svg)

Prefer `SubscribeKvEvents` when the engine serves it. Each batch has a
sequence number, a timestamp, and a data-parallel rank. If the subscription
fails after acceptance, the final response carries an `EngineError`, and the
stream closes with gRPC `OK`.

Reference: [KV connector and KV events](../api/kv.md#kv-connector-and-kv-events).

## Add a separate encoder

An encoder engine turns media inputs into encoded outputs that another
engine consumes. The client receives an opaque `EncodedMediaRef` and forwards
it. The client never reads the reference and never holds tensor data.

![The E/P/D flow with a separate encoder](../assets/diagrams/epd-handoff.svg)

The diagram shows E/P/D. In E+PD, the client sends the second request to the
combined worker, which consumes the reference and returns tokens.

1. Send `Encode` with a request ID, a model, and at least one media item.
   `Encode` is unary, so a failure is a gRPC status.
2. Put the returned reference in `GenerateRequest.encoded_media`. Repeat the
   same ordered media. If you gave prompt or token context to `Encode`, repeat
   the same context.
3. Continue with the prefill and decode flow.

The client has four duties after it learns a reference:

| Duty | Detail |
| --- | --- |
| Deliver it or release it | If delivery to the consumer fails or is uncertain, call `ReleaseEncodedMedia` at the original producer. Release is safe even when it races a claim. |
| Never reuse it | A reference admits one claim. After you submit a consuming request, do not retry an uncertain outcome with the same reference. Encode again. |
| Keep the two handoffs apart | `encoded_media` and `kv.session` are mutually exclusive in one request. |
| Stop on an encoder failure | Do not forward partially prepared media inputs to the next engine. |

Check two compatibility points before you deploy:

- Test the exact encoder and consumer combination, and pin the engine builds
  by `schema_release`. An older `Generate` handler can ignore the
  `encoded_media` field, so a working `Generate` call does not prove support.
- Encoding and KV handoff are separate operations. Validate that the backend
  supports them together for E/P/D.

Reference: [Media encoding and output ownership](../api/encoding.md). That
page also defines the consumer recovery policy and the settlement rules for
engine implementers.

## Checklist

- [ ] Check the role of each engine before you send a request.
- [ ] Forward `KvSessionRef` and `EncodedMediaRef` unchanged.
- [ ] Treat `PrefillReady` as the end of a successful prefill stream.
- [ ] Release an encoded-media reference that you cannot deliver.
- [ ] Never retry a consuming request with the same reference.
- [ ] Pin and test the engine combination that you deploy.
