<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Disaggregated serving and KV API

[Documentation](../README.md) / [API reference](../api.md) / Disaggregated serving and KV API

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`kv.proto`](../../proto/openengine/v1/kv.proto) | `Control.GetKvEventSources`, `Control.SubscribeKvEvents` | [Disaggregated serving](../guides/disaggregated-serving.md) |

This page defines the KV session handoff between a prefill engine and a
decode engine, and the KV cache events that a router uses for KV-aware
routing.

## KV session handoff

The core API makes prefill/decode handoff explicit through
`GenerateRequest.kv.session` and `PrefillReady`, while engines own KV transfer
mechanics and session lifetime.

```protobuf
message KvSessionRef {
  string session_id = 1;
  string transfer_backend = 2;
  repeated KvEndpoint endpoints = 3;
  uint32 dp_rank = 4;
  google.protobuf.Struct attributes_struct = 5; // type-preserving KV-transfer params
}

message KvEndpoint {
  string host = 1;
  uint32 port = 2;
  string protocol = 3; // grpc, nixl, ucx, tcp, shm, etc.
}
```

`attributes_struct` requires `import "google/protobuf/struct.proto";` at the
top of the proto.

`attributes_struct` preserves number, boolean, array, and object types. Struct
numbers are IEEE-754 doubles, so 64-bit identifiers above 2^53 must use decimal
strings. Opaque binary values must use base64 strings. Engine-specific transfer
and rendezvous data belongs in this structure; clients preserve it unchanged
when forwarding a handoff.

The diagram shows one request that crosses a prefill engine and a decode
engine.

![The prefill and decode flow with the KV session handoff](../assets/diagrams/kv-handoff.svg)

Prefill flow:

1. Client sends `GenerateRequest` to a `PREFILL` engine, optionally with
   [`encoded_media`](encoding.md#encode-and-consume) from a separate encoder.
2. Engine returns a `KvSessionRef` in the terminal `PrefillReady` response when
   decode may attach.
3. Engine owns KV session lifetime and cleanup, including finish, abort, shutdown, timeout, and transfer failure paths.
4. An accepted prefill failure produces one terminal `EngineError` instead.

Decode flow:

1. Client sends `GenerateRequest` to a `DECODE` engine with `kv.session` set.
2. Decode engine validates the session and transfer backend.  
3. Decode engine generates tokens.

## KV connector and KV events

OpenEngine should support two KV-event modes:

1. Native OpenEngine stream: `SubscribeKvEvents` returns envelopes containing
   typed protobuf batches.
2. Compatibility source discovery: `GetKvEventSources` advertises existing
   engine-native sources such as SGLang/vLLM ZMQ publishers.

`KvConnectorInfo` describes the disaggregation transfer connector. It is static
per deployment and is reported once through `ServerInfo.kv_connector`
(`GetServerInfo`), not a dedicated RPC.

```protobuf
message KvConnectorInfo {
  optional bool enabled = 1;
  string transfer_backend = 2;
  repeated KvEndpoint local_endpoints = 3;
  repeated string supported_protocols = 4;
  optional bool supports_remote_prefill = 5;
  optional bool supports_decode_pull = 6;
  optional bool supports_abort_cleanup = 7;
  optional uint32 schema_version = 8;
}

message GetKvEventSourcesRequest {
  repeated uint32 data_parallel_ranks = 1;
}

message GetKvEventSourcesResponse {
  repeated KvEventSource sources = 1;
}

message KvEventSource {
  string transport = 1;          // grpc, zmq
  KvEndpoint endpoint_addr = 2; // connectable host:port, never a bind wildcard
  string topic = 3;
  string replay_endpoint = 4;    // optional, for ZMQ replay
  optional uint32 data_parallel_rank = 5;
  string encoding = 6;           // protobuf, msgpack
  optional uint32 schema_version = 7;
  optional uint32 buffer_steps = 8;
  optional uint32 hwm = 9;
  optional uint32 max_queue_size = 10;
}

message SubscribeKvEventsRequest {
  repeated uint32 data_parallel_ranks = 1;
  bool include_snapshot = 2;
  uint64 start_sequence_number = 3;
}

message SubscribeKvEventsResponse {
  oneof event {
    KvEventBatch batch = 1;
    EngineError error = 2;
  }
}

message KvEventBatch {
  uint64 sequence_number = 1;
  uint64 timestamp_unix_nanos = 2;
  uint32 data_parallel_rank = 3;
  repeated KvEvent events = 4;
}

message KvEvent {
  string request_id = 1;
  KvSessionRef kv_session = 2;

  oneof event {
    BlockStored block_stored = 10;
    BlockRemoved block_removed = 11;
    AllBlocksCleared all_blocks_cleared = 12;
  }
}

message BlockStored {
  repeated KvBlockHash block_hashes = 1;
  KvBlockHash parent_block_hash = 2;
  repeated uint32 token_ids = 3;
  uint32 block_size = 4;
  int64 lora_id = 5;
  string lora_name = 6;
  StorageMedium medium = 7;

  // vLLM-compatible optional metadata for reconstructing block keys.
  repeated OpaqueKeyTuple extra_keys = 20;
  uint32 group_idx = 21;
  string kv_cache_spec_kind = 22;
  uint32 kv_cache_spec_sliding_window = 23;
}

message BlockRemoved {
  repeated KvBlockHash block_hashes = 1;
  StorageMedium medium = 2;
  uint32 group_idx = 3;
}

message AllBlocksCleared {}

message KvBlockHash {
  bytes value = 1;
  string encoding = 2; // int64, string, bytes, engine_specific
}

message OpaqueKeyTuple {
  repeated string values = 1;
}

enum StorageMedium {
  STORAGE_MEDIUM_UNSPECIFIED = 0;
  STORAGE_MEDIUM_GPU = 1;
  STORAGE_MEDIUM_CPU_PINNED = 2;
  STORAGE_MEDIUM_DISK = 3;
  STORAGE_MEDIUM_EXTERNAL = 4;
}
```

Compatibility notes:

- SGLang/vLLM-style `BlockStored`, `BlockRemoved`, and `AllBlocksCleared` are first-class OpenEngine events.  
- OpenEngine preserves batch timestamp, DP-rank attribution, monotonic sequence numbers, replay start sequence, topic, endpoint, replay endpoint, buffer size, HWM, and queue-size metadata.  
- Native OpenEngine streams should use protobuf. Existing ZMQ/msgpack publishers can be exposed through `GetKvEventSources` during migration.  
- Clients should prefer `SubscribeKvEvents` when available and fall back to
  engine-native sources when advertised.
- `endpoint_addr` MUST carry a routable `host:port`, never a bind wildcard such
  as `*` or `0.0.0.0`.

After subscription acceptance, an application failure is the final
`SubscribeKvEventsResponse` with `error` set. No batch may follow it, and the
server closes the stream with gRPC `OK`.
