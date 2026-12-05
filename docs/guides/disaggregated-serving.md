<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Disaggregated serving

[Documentation](../README.md) / Guides / Disaggregated serving

In disaggregated serving, separate engines run the phases of one request. A
prefill engine processes the prompt and builds KV state, a decode engine
attaches to that state and generates tokens, and an optional encoder engine
prepares media inputs first.
[Concepts](../concepts.md#engine-roles-and-topologies) shows the topologies.

OpenEngine makes the handoffs between these engines explicit, but the engines
still own the transfers. The client or framework selects the engines, sends
the request to each one in order, and forwards each handoff reference
unchanged. The engines validate that each request fits their role, move KV
state and media outputs between themselves, and own the lifetime and cleanup
of that state, which includes settling a transfer before they free its
memory. The client frees nothing itself, except that it must release an
encoded-media reference that it cannot deliver.

This guide shows each flow from the side of the client or framework.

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

Forward the `KvSessionRef` unchanged, including `attributes_struct`, which
holds engine-specific transfer and rendezvous data. `KvSessionRef.dp_rank` is
the authoritative KV affinity. The `openengine-target-dp-rank` metadata key
is only a routing instruction, and if both reach the engine and disagree, the
engine returns `INVALID_ARGUMENT`.

A prefill that fails leaves no KV session to hand to the decode engine. An
accepted prefill that fails ends with one `EngineError`, and a rejected
prefill returns a non-OK gRPC status. The engines own the KV session
lifetime, so the client does not free KV state. To cancel, call
`Control.Abort` with the `request_id` or the `kv_session` at the engine that
serves the work.

[KV session handoff](../api/kv.md#kv-session-handoff) and
[Abort](../api/lifecycle.md#abort) have the rules.

## Route with KV events

A router that knows which engine holds which KV blocks can send a request to
the engine that already cached its prefix. An engine can expose its KV
events in two ways.

![How to find the KV events of an engine](../assets/diagrams/kv-event-sources.svg)

Prefer `SubscribeKvEvents` when the engine serves it. Each batch has a
sequence number, a timestamp, and a data-parallel rank. If the subscription
fails after acceptance, the final response carries an `EngineError`, and the
stream closes with gRPC `OK`. See
[KV connector and KV events](../api/kv.md#kv-connector-and-kv-events).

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

After the client learns a reference, it must deliver the reference or release
it. If delivery to the consumer fails or is uncertain, call
`ReleaseEncodedMedia` at the original producer; release is safe even when it
races a claim. A reference admits one claim, so after you submit a consuming
request, do not retry an uncertain outcome with the same reference. Encode
again. `encoded_media` and `kv.session` are mutually exclusive in one
request. If the encoder fails, stop, and do not forward partially prepared
media inputs to the next engine.

Before you deploy, test the exact encoder and consumer combination, and pin
the engine builds by `schema_release`. An older `Generate` handler can ignore
the `encoded_media` field, so a working `Generate` call does not prove
support. Encoding and KV handoff are also separate operations, so validate
that the backend supports them together for E/P/D.

[Media encoding and output ownership](../api/encoding.md) has the rules. It
also defines the consumer recovery policy and the settlement rules for engine
implementers.
