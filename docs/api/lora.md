<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# LoRA lifecycle

[Documentation](../README.md) / [API reference](../api.md) / LoRA lifecycle

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`lora.proto`](../../proto/openengine/v1/lora.proto) | `Control.LoadLora`, `Control.UnloadLora`, `Control.ListLoras` | [Implement an engine](../guides/engine.md) |

These RPCs manage the LoRA adapters resident in an engine. A generation
request selects a loaded adapter with `GenerateRequest.lora_name`. A model
advertises support with [`ModelInfo.supports_lora`](model.md).

## Messages

```protobuf
message LoraAdapter {
  int64 lora_id = 1;
  string lora_name = 2;
  string source_path = 3;
}

message LoadLoraRequest {
  LoraAdapter adapter = 1;
}

message LoadLoraResponse {
  LoraAdapter adapter = 1;
  bool already_loaded = 2;
}

message UnloadLoraRequest {
  string lora_name = 1;
}

message UnloadLoraResponse {
  LoraAdapter adapter = 1;
}

message ListLorasRequest {}

message ListLorasResponse {
  repeated LoraAdapter adapters = 1;
}
```

## Rules

- `lora_id` must be positive.
- `lora_name` must be non-empty.
- `source_path` must be an absolute directory visible to the engine.
- Loading the same ID, name, and path twice is idempotent.
- A conflicting ID, name, or path returns `ALREADY_EXISTS`.
- An unknown adapter returns `NOT_FOUND`.
- A LoRA-disabled engine returns `FAILED_PRECONDITION`.
