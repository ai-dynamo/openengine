<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Standard errors

[Documentation](../README.md) / [API reference](../api.md) / Standard errors

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`error.proto`](../../proto/openengine/v1/error.proto) | Every RPC | [Integrate a client](../guides/client.md), [Implement an engine](../guides/engine.md) |

## Messages

```protobuf
message EngineError {
  ErrorCode code = 1;
  string message = 2;
  bool retryable = 3;
}

enum ErrorCode {
  ERROR_CODE_UNSPECIFIED = 0;
  ERROR_CODE_INVALID_ARGUMENT = 1;
  ERROR_CODE_UNSUPPORTED_FEATURE = 2;
  ERROR_CODE_ROLE_MISMATCH = 3;
  ERROR_CODE_MODEL_NOT_FOUND = 4;
  ERROR_CODE_OVERLOADED = 5;
  ERROR_CODE_REQUEST_NOT_FOUND = 6;
  ERROR_CODE_DUPLICATE_REQUEST = 7;
  ERROR_CODE_KV_SESSION_NOT_FOUND = 8;
  ERROR_CODE_KV_TRANSFER_FAILED = 9;
  ERROR_CODE_CANCELLED = 10;
  ERROR_CODE_INTERNAL = 11;
}
```

## Which transport carries a failure

![Decision tree for the transport that carries a failure](../assets/diagrams/failure-transport.svg)

Errors have exactly one transport based on when and where they occur:

| Phase | Representation | Stream termination |
| --- | --- | --- |
| Before request acceptance | Non-OK gRPC status | No response event |
| Accepted request, application failure | Exactly one terminal `EngineError` event | gRPC `OK` after the event |
| Transport or gRPC framework failure | Non-OK gRPC status | No synthesized `EngineError` |

Acceptance is the boundary after synchronous validation and admission succeed
and the server commits the operation for execution. Unary RPCs have no separate
accepted stream phase and report failures with non-OK gRPC status.

`GenerationFinished` is terminal for its `output_index`; other output indexes
may continue. The last `GenerationFinished` ends a successful aggregated or
decode stream, `PrefillReady` ends a successful prefill stream, and
`EngineError` ends any failed generation stream. An `EngineError` also
terminates a KV-event subscription. No response may follow a terminal
`EngineError`. Application failure is not a `GenerationFinished` reason.

`retryable` states whether the unchanged operation can succeed on retry.
