<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Generation API

[Documentation](../README.md) / [API reference](../api.md) / Generation API

| Schema | RPCs | Guides |
| --- | --- | --- |
| [`generation.proto`](../../proto/openengine/v1/generation.proto) | `Inference.Generate` | [Integrate a client](../guides/client.md), [Disaggregated serving](../guides/disaggregated-serving.md) |

Generation is the core runtime completion primitive. Frontends or gateways may lower OpenAI chat-completion requests into this shape after applying chat templates and tokenization.

Three parts of a generation request have their rules on other pages:

- `KvSessionRef`, `KvOptions.session`, and `PrefillReady.kv_session`: [KV session handoff](kv.md#kv-session-handoff).
- `EncodedMediaRef`, and the rule that `encoded_media` is not valid with `kv.session`: [Encode and consume](encoding.md#encode-and-consume).
- The `openengine-priority` metadata key: [gRPC request metadata](../api.md#grpc-request-metadata).

## Request messages

```protobuf
message GenerateRequest {
  string request_id = 1;
  string model = 2;

  oneof input {
    string prompt = 3;
    TokenIds token_ids = 4;
  }

  SamplingParams sampling = 5;
  StoppingOptions stopping = 6;
  ResponseOptions response = 7;
  KvOptions kv = 8;
  GuidedDecoding guided = 9;

  repeated MediaItem media = 10;
  string lora_name = 11;
  google.protobuf.Struct extra = 12; // Engine-specific, non-portable; may be ignored.
  EncodedMediaRef encoded_media = 13;
}

message TokenIds {
  repeated uint32 ids = 1;
}

message SamplingParams {
  optional double temperature = 1;
  optional double top_p = 2;
  optional int32 top_k = 3;
  optional double min_p = 4;
  optional double frequency_penalty = 5;
  optional double presence_penalty = 6;
  optional double repetition_penalty = 7;
  optional uint64 seed = 8;
  optional uint32 num_sequences = 9;
}

message StoppingOptions {
  optional uint32 max_tokens = 1;
  optional uint32 min_tokens = 2;
  repeated StopCondition conditions = 3;
  optional bool ignore_eos = 4;
  optional bool include_stop_in_output = 5;
}

message ResponseOptions {
  optional bool return_prompt_logprobs = 1;
  CandidateTokenSelection prompt_candidates = 2;
  optional bool return_output_logprobs = 3;
  CandidateTokenSelection output_candidates = 4;
  optional uint32 prompt_logprob_start = 5;
}

message CandidateTokenSelection {
  oneof selection {
    uint32 top_n = 1;
    TokenIds token_ids = 2;
    AllCandidates all = 3;
  }
}

message AllCandidates {}

message KvOptions {
  KvSessionRef session = 1;
  optional bool bypass_prefix_cache = 2;
  optional string cache_salt = 3;
}

message StopCondition {
  oneof condition {
    string stop_text = 1;
    uint32 stop_token_id = 2;
  }
}

// Multimodal modality discriminator. UNSPECIFIED means the sender left it unset.
enum Modality {
  MODALITY_UNSPECIFIED = 0;
  MODALITY_IMAGE = 1;
  MODALITY_VIDEO = 2;
  MODALITY_AUDIO = 3;
}

// A single multimodal input. Exactly one `source` should be set. The engine
// owns fetch, decode, and preprocessing, so pre-decoded or RDMA media
// descriptors are not represented here.
message MediaItem {
  Modality modality = 1;
  oneof source {
    string url       = 2;   // http(s):// -- engine fetches
    string data_uri  = 3;   // data:<mime>;base64,<...> -- engine decodes
    bytes  raw_bytes = 4;   // pre-fetched bytes -- engine still preprocesses
  }
  string mime_type = 5;     // optional, hints raw_bytes decode
  string uuid      = 6;     // optional caller id / mm_hash
}

message GuidedDecoding {
  oneof guide {
    string json_schema = 1;
    string regex = 2;
    string ebnf_grammar = 3;
    string structural_tag = 4;
    ChoiceConstraint choice = 5;
    JsonObjectConstraint json_object = 6;
  }
  string backend = 7;
}

message ChoiceConstraint {
  repeated string choices = 1;
}

message JsonObjectConstraint {}
```

## Request behavior

`SamplingParams` follows native engine sampling APIs, while stopping, returned
data, and KV/cache behavior remain separate option groups. Guided decoding stays
top-level as a distinct structured-output mode. Optional scalars preserve the
distinction between an engine default and explicit zero or `false`.

`openengine-priority` uses higher values for higher scheduling priority.
`num_sequences` defaults to one when omitted and must be greater than zero when
present.
`CandidateTokenSelection` requests either the top N candidates, explicit token
IDs, or the full vocabulary at each prompt or output position. Select all
candidates with `all {}` and JSON-object guidance with `json_object {}`.

`Generate` is always a server-streaming RPC, so response options do not carry a
second streaming switch.

`media` order is significant and is preserved independently of modality. Each
item uses exactly one source. Engines reject unsupported modalities or source
encodings rather than silently ignoring them.

`include_stop_in_output` controls whether a matched caller-supplied stop token
or string remains in emitted output. `bypass_prefix_cache = true` skips prefix
cache reuse but does not prevent newly computed blocks from being cached.
`cache_salt` namespaces the prefix-cache key.

`GenerateRequest.extra` carries engine-specific parameters that have no
portable field. It is an intentional escape hatch so an engine can expose a
native knob without a schema revision, and so a client can adopt OpenEngine
before every parameter it needs is standardized. It is explicitly outside the
portable contract: an engine may ignore keys it does not recognize, every
request must remain valid with `extra` empty, and clients must not depend on
`extra` for correctness. Parameters that prove broadly useful should be
promoted to typed fields in a later revision.

## Response messages

```protobuf
message GenerateResponse {
  string request_id = 1;

  oneof event {
    PromptOutput prompt = 2;
    TokenOutput token = 3;
    PrefillReady prefill_ready = 4;
    GenerationFinished finished = 5;
    EngineError error = 6;
  }

  Usage usage = 10;
}

message PromptOutput {
  repeated TokenInfo tokens = 1;
}

message TokenOutput {
  optional uint32 output_index = 1;
  repeated TokenInfo tokens = 2;
  string text = 3;
}

message TokenInfo {
  uint32 token_id = 1;
  string token = 2;
  optional double logprob = 3;
  optional uint32 rank = 4;
  repeated LogProb candidates = 5;
}

message LogProb {
  uint32 token_id = 1;
  double logprob = 2;
  string token = 3;
  optional uint32 rank = 4;
}

message PrefillReady {
  KvSessionRef kv_session = 1;
}

message GenerationFinished {
  optional uint32 output_index = 1;
  FinishReason reason = 2;
  string message = 3;
  StopMatch stop_match = 4;
}

message StopMatch {
  oneof match {
    uint32 stop_token_id = 1;
    string stop_text = 2;
    uint32 eos_token_id = 3;
  }
}

enum FinishReason {
  FINISH_REASON_UNSPECIFIED = 0;
  FINISH_REASON_STOP = 1;
  FINISH_REASON_LENGTH = 2;
  FINISH_REASON_CANCELLED = 3;
}

message Usage {
  uint32 prompt_tokens = 1;
  uint32 completion_tokens = 2;
  uint32 total_tokens = 3;
  optional uint32 cached_prompt_tokens = 4;
  optional uint32 reasoning_tokens = 5;
}
```

## Stream events and termination

The diagram shows one possible event order for a request. The text after it
is the rule, and it does not fix the position of `PromptOutput` in the stream.

![The events of one Generate stream](../assets/diagrams/generate-stream.svg)

| The stream ends with | When |
| --- | --- |
| The last `GenerationFinished` | An aggregated or decode request succeeds. Each requested output gets exactly one. |
| `PrefillReady` | A prefill-only request succeeds. |
| `EngineError` | An accepted request fails. It ends every output, and no event follows it. |

[Errors](errors.md) defines which failures use a gRPC status instead of
`EngineError`.

`PromptOutput` and `PrefillReady` are request-scoped. `TokenOutput` and
`GenerationFinished` are output-scoped and must carry `output_index`, including
index zero. An index is stable for the request and ranges from `0` through
`num_sequences - 1`.

`PromptOutput` is emitted at most once when prompt token information is
requested. Each prompt or output token is represented by one `TokenInfo`, so
its ID, text, score, rank, and candidates cannot become positionally
misaligned. The first prompt token has no conditional probability and therefore
omits `logprob` and `rank` and has no candidates. Candidate entries for other
tokens follow the corresponding prompt or output candidate selection.

Every `TokenOutput` contains only newly emitted token records and detokenized
text; neither field is cumulative. After `GenerationFinished` for an index, the
engine must not emit another token or terminal event for that index. A
successful aggregated or decode request emits exactly one
`GenerationFinished` for each requested output. `PrefillReady` is the terminal
success event for a prefill-only request. Encoding uses the separate unary
`Encode` RPC and does not emit generation events.

`EngineError` is request-scoped and terminal. It terminates all outputs and may
replace `GenerationFinished` for outputs that had not completed. No event may
follow it. `Usage` is cumulative across every output in the request and is set
only on the final response, which is the last `GenerationFinished`,
`PrefillReady`, or the terminal `EngineError`.

When `FinishReason` is `STOP`, `stop_match` identifies the matched caller stop
token, stop string, or model EOS token. `cached_prompt_tokens` is a subset of
`prompt_tokens`; `reasoning_tokens` is a subset of `completion_tokens`.
