<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Model identity and capabilities

[Documentation](../README.md) / [API reference](../api.md) / Model identity and capabilities

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`model.proto`](../../proto/openengine/v1/model.proto) | `Control.GetModelInfo` | [Integrate a client](../guides/client.md), [Implement an engine](../guides/engine.md) |

`GetModelInfo` reports the limits and features of one served model. A client
reads it before it sends a request, so that it can reject an unsupported
request or select a compatible worker. Optional scalars and enum values follow
the [conventions](../api.md#conventions).

## Messages

```protobuf
message GetModelInfoRequest {
  string model = 1;
}

message ModelInfo {
  string model_id = 1;
  string served_model_name = 2;
  repeated string served_model_aliases = 3;
  optional uint32 max_context_length = 4; // Effective context-window limit in this deployment.
  optional uint32 max_output_tokens = 5; // Effective generated-token limit in this deployment.
  repeated string tokenizer_modes = 10;

  optional bool supports_text_input = 20;
  optional bool supports_token_ids_input = 21;
  GenerationCapabilities generation = 22;
  optional bool supports_lora = 23;
  optional bool supports_multimodal = 24;

  string reasoning_parser = 25;
  string tool_call_parser = 26;
  google.protobuf.Struct extra = 28; // Engine-specific, non-portable; read opportunistically.
}


message GenerationCapabilities {
  LogprobCapabilities prompt_logprobs = 1;
  LogprobCapabilities output_logprobs = 2;
  GuidedDecodingCapabilities guided_decoding = 3;
  optional uint32 max_num_sequences = 4;
  optional bool supports_priority = 5;
  optional bool supports_stop_in_output = 6;
  optional bool supports_cache_salt = 7;
  optional bool supports_prefix_cache_bypass = 8;
}

message LogprobCapabilities {
  optional bool supported = 1;
  repeated CandidateTokenSelectionMode candidate_selection_modes = 2;
  optional uint32 max_top_n = 3;
}

enum CandidateTokenSelectionMode {
  CANDIDATE_TOKEN_SELECTION_MODE_UNSPECIFIED = 0;
  CANDIDATE_TOKEN_SELECTION_MODE_TOP_N = 1;
  CANDIDATE_TOKEN_SELECTION_MODE_TOKEN_IDS = 2;
  CANDIDATE_TOKEN_SELECTION_MODE_ALL = 3;
}

message GuidedDecodingCapabilities {
  optional bool supported = 1;
  repeated GuidedDecodingMode modes = 2;
}

enum GuidedDecodingMode {
  GUIDED_DECODING_MODE_UNSPECIFIED = 0;
  GUIDED_DECODING_MODE_JSON_SCHEMA = 1;
  GUIDED_DECODING_MODE_REGEX = 2;
  GUIDED_DECODING_MODE_EBNF_GRAMMAR = 3;
  GUIDED_DECODING_MODE_STRUCTURAL_TAG = 4;
  GUIDED_DECODING_MODE_CHOICE = 5;
  GUIDED_DECODING_MODE_JSON_OBJECT = 6;
}
```

## Field semantics

`GetModelInfoRequest.model` is required and selects one of
`ServerInfo.supported_models`; an unknown model returns gRPC `NOT_FOUND`.
`model_id` is the canonical model and tokenizer source used by the deployment,
`served_model_name` is the primary name accepted by generation APIs, and
`served_model_aliases` contains every additional accepted name.
`tokenizer_modes` lists tokenizer modes the deployment can accept or expose.
`max_context_length` and `max_output_tokens` are the effective limits for the
selected model in this deployment. KV layout and scheduler capacity are reported
once through `ServerInfo.capacity`, not repeated as model identity.
Capability submessages distinguish unreported support (message absent) from
reported support or lack of support (`supported = true` or `false`). Candidate
selection modes and `max_top_n` are reported independently for prompt and
output logprobs. `supports_priority` advertises support for the
`openengine-priority` metadata key. The remaining generation fields advertise
support and limits for the corresponding request options.

`supports_lora=true` means the engine accepts `GenerateRequest.lora_name` and
the LoRA lifecycle RPCs on `Control`.

`supports_multimodal=true` means the model accepts at least one media modality.
The server validates the requested modality and engine role before admitting
the request.
