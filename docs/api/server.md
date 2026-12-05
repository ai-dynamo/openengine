<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Server identity, capacity, roles, and load

[Documentation](../README.md) / [API reference](../api.md) / Server identity, capacity, roles, and load

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`server.proto`](../../proto/openengine/v1/server.proto) | `Control.GetServerInfo`, `Control.GetLoad` | [Integrate a client](../guides/client.md), [Implement an engine](../guides/engine.md) |

`GetServerInfo` reports what an engine is and how it is deployed. `GetLoad`
reports how busy the engine is now. Optional scalars, enum values, and time
fields follow the [conventions](../api.md#conventions).

## Server identity and deployment capacity

```protobuf
enum EngineRole {
  ENGINE_ROLE_UNSPECIFIED = 0;
  ENGINE_ROLE_AGGREGATED = 1;
  ENGINE_ROLE_PREFILL = 2;
  ENGINE_ROLE_DECODE = 3;
  ENGINE_ROLE_ENCODER = 4;
}

message GetServerInfoRequest {}

message ServerInfo {
  string engine_name = 1;          // sglang, vllm, tensorrt_llm, etc.
  string engine_version = 2;
  EngineRole engine_role = 3;
  string instance_id = 4;
  repeated string supported_models = 5;
  ParallelismInfo parallelism = 6;
  KvConnectorInfo kv_connector = 7;
  uint32 schema_revision = 8;         // Contract revision implemented; zero is invalid.
  uint32 minimum_client_revision = 9; // Oldest compatible contract revision.
  string schema_release = 10;         // OpenEngine Git commit; older releases used a Buf commit.
  DeploymentCapacity capacity = 11; // Configured capacity for this deployed server.
  google.protobuf.Struct extra = 12; // Engine-specific, non-portable; read opportunistically.
}

message DeploymentCapacity {
  optional uint32 kv_block_size = 1; // Tokens per deployed KV-cache block.
  optional uint64 total_kv_blocks = 2; // Allocatable KV blocks in the reporting scope.
  optional uint64 max_running_requests = 3; // Concurrent running-request ceiling.
  optional uint64 max_batched_tokens = 4; // Scheduler token ceiling per batch.
  optional uint32 max_loras = 5; // Maximum simultaneously resident LoRA adapters.
}

message ParallelismInfo {
  optional uint32 tensor_parallel_size = 1;
  optional uint32 pipeline_parallel_size = 2;
  optional uint32 data_parallel_size = 3;
  optional uint32 data_parallel_rank = 4;
  optional uint32 data_parallel_start_rank = 5;
  optional uint32 decode_context_parallel_size = 6; // Ranks per decode-context group; at least 1.
}
```

### Required identity and compatibility fields

Every server must populate the following fields.

- `schema_revision` with the exact monotonically increasing contract revision it
  implements. Zero is invalid.
- `minimum_client_revision` with the oldest client revision the server supports.
  A client below this revision must reject the server as incompatible.
- `schema_release` with the full 40-character OpenEngine Git commit used for the schema. Starting with 0.2.1, published servers report the commit pointed to by the signed release tag. Source builds report the commit used to generate their bindings. Older servers can report a 32-character Buf module commit. Clients that pin tested releases should retain the legacy IDs they support and add the Git SHAs of newly tested releases.

See the [Buf module document](../../proto/buf.md) for the current wire revision and minimum client revision.

Clients should also define the oldest server revision they support and fail
closed when the advertised revision or release is outside their tested
compatibility range. This makes schema drift visible even while the package
name remains `openengine.v1`.

[Versioning and compatibility](../versioning.md) explains how the revision,
the release, and the release tags relate.

### Parallelism and capacity

`decode_context_parallel_size` reports the number of ranks across which decode
context is sharded. It describes a group within the server's execution topology
and does not, by itself, imply additional workers beyond the reported tensor,
pipeline, and data-parallel topology. When present, the value must be at least
one; one means decode-context parallelism is disabled.

`DeploymentCapacity` reports configured capacity for the deployed server, not
model identity. `kv_block_size` is the number of tokens in a deployed KV block;
`total_kv_blocks` is the allocatable block count in the server's reporting
scope; `max_running_requests` and `max_batched_tokens` are configured scheduler
ceilings; and `max_loras` is the maximum number of simultaneously resident LoRA
adapters. Dynamic and per-rank utilization remains in `LoadInfo`.

## Engine roles

[Concepts](../concepts.md#engine-roles-and-topologies) shows how the roles
combine into deployment topologies.

Role semantics:

- `AGGREGATED`: accepts normal generation requests and returns tokens.  
- `PREFILL`: accepts prefill requests, builds KV state, emits handoff/session readiness, and does not perform normal decode generation.  
- `DECODE`: accepts decode requests with KV session/handoff metadata and returns generated tokens.  
- `ENCODER`: accepts `Encode` and produces encoded-media references; rejects `Generate`.
- Engines must validate role/request compatibility before acceptance and return a
  non-OK gRPC status on mismatch.

## Load reporting

`GetLoad` returns a structured point-in-time load snapshot for schedulers and
admission controllers. It is not a replacement for Prometheus metrics; it is
the engine-facing control-plane signal for request routing and overload
decisions.

```protobuf
message GetLoadRequest {
  bool include_per_rank = 1;
}

message LoadInfo {
  string instance_id = 1;
  optional uint64 timestamp_unix_nanos = 2;
  optional uint32 running_requests = 3;
  optional uint32 queued_requests = 4;
  optional uint32 active_kv_sessions = 5;
  optional uint64 used_kv_blocks = 6;
  optional uint64 total_kv_blocks = 7;
  optional uint64 running_tokens = 8;
  optional uint64 waiting_tokens = 9;
  optional uint32 prefill_batch_size = 10;
  optional uint32 decode_batch_size = 11;
  repeated RankLoadInfo ranks = 20;
  google.protobuf.Struct attributes = 30;
}

message RankLoadInfo {
  optional uint32 data_parallel_rank = 1;
  optional uint32 running_requests = 2;
  optional uint32 queued_requests = 3;
  optional uint64 used_kv_blocks = 4;
  optional uint64 total_kv_blocks = 5;
  optional uint32 prefill_batch_size = 6;
  optional uint32 decode_batch_size = 7;
}
```

Every load scalar has explicit presence. Absent means unavailable in that
engine or snapshot; present zero means the measured load is zero.

`LoadInfo.attributes` carries engine-specific metrics as a
`google.protobuf.Struct`, so numeric, boolean, and list values keep their JSON
type on the wire instead of being flattened to strings. `Struct` numbers are
IEEE-754 doubles (exact only to 2^53); carry larger integers as strings.
