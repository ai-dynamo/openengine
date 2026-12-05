<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Health, abort, and shutdown

[Documentation](../README.md) / [API reference](../api.md) / Health, abort, and shutdown

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`lifecycle.proto`](../../proto/openengine/v1/lifecycle.proto) | `Control.Health`, `Control.Abort`, `Control.Shutdown`, `grpc.health.v1.Health` | [Integrate a client](../guides/client.md), [Implement an engine](../guides/engine.md) |

## Standard gRPC health

OpenEngine servers expose the standard `grpc.health.v1.Health` service on the same gRPC endpoint as the OpenEngine services. Use `Health.Check` for point-in-time probes and `Health.Watch` for an initial status followed by changes. These RPCs are defined by the standard gRPC health protocol; they do not use the OpenEngine `HealthRequest` or `HealthResponse` messages below.

The named `liveness` service reports whether the engine can continue operating or recover without a process restart. The named `readiness` service reports whether the model and all required workers can accept and process new inference requests. The empty service name reports the same status as `readiness`. Implementations expose these names consistently to clients and probes.

| Engine condition | `liveness` | `readiness` |
| --- | --- | --- |
| Listener unavailable or process exited | Unavailable | Unavailable |
| Initialization, resume, or recoverable operation prevents inference | `SERVING` while recovery proceeds normally | `NOT_SERVING` |
| Ready for inference | `SERVING` | `SERVING` |
| Intentional pause, sleep, or inference-blocking update | `SERVING` absent an independent failure | `NOT_SERVING` |
| Fatal engine or required-worker failure requiring restart | `NOT_SERVING` | `NOT_SERVING` |
| Orderly shutdown without an independent fatal failure | `SERVING` while the listener remains available | `NOT_SERVING` |

The diagram shows the same statuses across one engine lifetime. The table is
the rule.

![The standard gRPC health statuses across one engine lifetime](../assets/diagrams/health-states.svg)

From each of the three states in the dashed box, the engine can accept a
shutdown or fail fatally. A fatal status stays fatal during shutdown.

Before the listener binds, health is unavailable. Once bound, it must remain responsive during initialization and supported blocking operations. The engine determines when initialization or recovery has exhausted its budget and a restart is required. A deliberate pause alone does not fail liveness. Normal queuing, invalid requests, and other errors that do not prevent inference leave health unchanged. The first `Check` or `Watch` response may already be `SERVING`.

For a known service, `Check` and `Watch` report the same current status. `Watch` sends the current status first, then reports subsequent changes; rapid transitions may be coalesced. For an unknown service, `Check` returns `NOT_FOUND` and `Watch` reports `SERVICE_UNKNOWN` as specified by the standard health protocol. A client watching `readiness` treats `NOT_SERVING`, unknown status, stream failure, and stream closure as unavailable, and re-establishes health and engine identity before routing again. Stream silence alone does not imply a broken connection; use bounded transport checks.

## Control.Health

`Control.Health` is a separate OpenEngine RPC for detailed checks and optional inference probing. Its result can lead or lag the published standard health status while the engine refreshes it. Implementations document their refresh and failure policy; standard health probes should not require inference work.

```protobuf
message HealthRequest {
  // False means a lightweight readiness/liveness check. True asks the engine to
  // run a role-appropriate minimal inference probe and report it as a check.
  bool include_inference_probe = 1;

  // Optional. Used when include_inference_probe is true. Empty means engine
  // default served model.
  string model = 2;

  // Optional expected role for role-specific inference probes.
  EngineRole role = 3;
}

message HealthResponse {
  HealthState state = 1;
  repeated HealthCheck checks = 2;
}

enum HealthState {
  HEALTH_STATE_UNSPECIFIED = 0;
  HEALTH_STATE_STARTING = 1;
  HEALTH_STATE_READY = 2;
  HEALTH_STATE_DEGRADED = 3;
  HEALTH_STATE_NOT_READY = 4;
}

message HealthCheck {
  string name = 1; // grpc, scheduler, model, kv_connector, role, inference_probe
  HealthState state = 2;
  string message = 3;
}
```

## Abort

```protobuf
message AbortRequest {
  oneof target {
    string request_id = 1;
    KvSessionRef kv_session = 2;
    AllRequests all_requests = 3;
  }
}

message AllRequests {}

message AbortResponse {
  AbortStatus status = 1;
  string message = 2;
}

enum AbortStatus {
  ABORT_STATUS_UNSPECIFIED = 0;
  ABORT_STATUS_ABORTED = 1;
  ABORT_STATUS_ALREADY_FINISHED = 2;
}
```

Abort applies to active requests; use `ReleaseEncodedMedia` for completed
encoder outputs. Exactly one abort target must be set. Use `all_requests {}` to abort every
request; omitting the target returns gRPC `INVALID_ARGUMENT`. An unknown request
or KV session target returns gRPC `NOT_FOUND`; an engine that does not support
abort returns gRPC `UNIMPLEMENTED`. `ALREADY_FINISHED` remains a successful
idempotent outcome rather than an error.

## Engine shutdown

```protobuf
message ShutdownRequest {
  string expected_instance_id = 1;
}

message ShutdownResponse {
  ShutdownStatus status = 1;
  string instance_id = 2;
}

enum ShutdownStatus {
  SHUTDOWN_STATUS_UNSPECIFIED = 0;
  SHUTDOWN_STATUS_ACCEPTED = 1;
  SHUTDOWN_STATUS_ALREADY_STOPPING = 2;
}
```

![The engine shutdown flow](../assets/diagrams/shutdown.svg)

`Shutdown` stops the entire serving group for one engine lifetime, including
attached frontends and required engine workers. `expected_instance_id` must
equal the intended engine's `ServerInfo.instance_id`. An empty ID returns gRPC
`INVALID_ARGUMENT`; a different ID returns `FAILED_PRECONDITION`. Rejections
must leave admission, health, and lifecycle state unchanged, including when
forwarded through an attached frontend. Check identity before checking whether
the engine is already stopping.

`ACCEPTED` means the lifecycle owner has committed to shutdown and closed new
inference and inference-probe admission. Existing admitted work, including encoding, follows the
implementation's documented shutdown grace policy. `ALREADY_STOPPING` is a
successful repeat for the same lifetime and does not start cleanup again.
The response echoes that lifetime's ID. Neither status promises that cleanup
has completed or that the process has exited. Accepted shutdown continues if
the caller cancels or loses its connection. A lost response is an uncertain
outcome: reconnect and check identity, and retry only with the original ID.
Servers without shutdown support return `UNIMPLEMENTED`.

During orderly shutdown, standard gRPC `readiness` becomes `NOT_SERVING`;
healthy liveness remains `SERVING` until listener closure, and an existing fatal
status remains fatal. `Control.Health` reports not-ready and must not launch new
inference probes. Implementations must prevent late health results from
restoring readiness and document their grace and cleanup limits.
