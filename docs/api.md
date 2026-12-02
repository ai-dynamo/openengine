<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# OpenEngine API v1

This is the human-readable reference for the
[`openengine.v1` schema](../proto/openengine/v1/). The proto package is the
source of truth.

---

## Service overview

```protobuf
syntax = "proto3";

package openengine.v1;

import "google/protobuf/struct.proto";

service Inference {
  // Core inference path.
  rpc Generate(GenerateRequest) returns (stream GenerateResponse);
}

service Encoder {
  rpc Encode(EncodeRequest) returns (EncodeResponse);
  rpc ReleaseEncodedMedia(ReleaseEncodedMediaRequest) returns (ReleaseEncodedMediaResponse);
}

service Control {
  // Runtime metadata and scheduling state.
  rpc GetServerInfo(GetServerInfoRequest) returns (ServerInfo);
  rpc GetModelInfo(GetModelInfoRequest) returns (ModelInfo);
  rpc GetLoad(GetLoadRequest) returns (LoadInfo);

  // Health and lifecycle.
  rpc Health(HealthRequest) returns (HealthResponse);
  rpc Abort(AbortRequest) returns (AbortResponse);
  rpc Shutdown(ShutdownRequest) returns (ShutdownResponse);

  // LoRA lifecycle.
  rpc LoadLora(LoadLoraRequest) returns (LoadLoraResponse);
  rpc UnloadLora(UnloadLoraRequest) returns (UnloadLoraResponse);
  rpc ListLoras(ListLorasRequest) returns (ListLorasResponse);

  // Disaggregated serving / KV transfer. Connector info: ServerInfo.kv_connector.
  rpc GetKvEventSources(GetKvEventSourcesRequest) returns (GetKvEventSourcesResponse);
  rpc SubscribeKvEvents(SubscribeKvEventsRequest) returns (stream SubscribeKvEventsResponse);
}
```

`Inference` is the generation data plane. `Encoder` is an optional service for
producing and releasing encoded-media outputs. Engines that do not implement
media encoding need not register it. `Control` is the discovery, lifecycle, and
coordination control plane; its existing `Abort` RPC also cancels active Encode
requests. Implementations may expose these services on the same listener, or
isolate them on separate listeners and access policies without
changing the protocol contract.

### gRPC request metadata

Routing, admission, and tracing context belongs in
[gRPC request metadata](https://grpc.io/docs/guides/metadata/) rather than
protobuf request payloads. OpenEngine defines these lowercase ASCII keys:

| Key | Value | Scope |
| --- | --- | --- |
| `openengine-routing-key` | Opaque non-empty ASCII routing key | Consistent hashing, tenancy, or other application routing |
| `openengine-target-dp-rank` | Base-10 `uint32` | Requested data-parallel routing target |
| `openengine-priority` | Base-10 `int32` | Admission priority; higher values have higher priority |
| `traceparent` | W3C Trace Context value | Portable distributed-trace parent |
| `tracestate` | W3C Trace Context value | Vendor-specific trace state associated with `traceparent` |

The `openengine-` prefix is reserved for this protocol. Clients send at most one
value for each OpenEngine key; malformed numeric values or repeated OpenEngine
keys return gRPC `INVALID_ARGUMENT`. Application-specific metadata may use other
gRPC metadata keys without adding fields to inference messages.

`openengine-target-dp-rank` is a routing instruction, not KV state. When a
request carries a `KvSessionRef`, its `dp_rank` is the authoritative KV-affinity
value. If both values reach the engine and disagree, the engine returns
`INVALID_ARGUMENT`. The priority key is used only when the selected model and
task advertise priority support.

All RPCs accept `traceparent` and `tracestate` and propagate them on downstream
RPCs according to [W3C Trace Context](https://www.w3.org/TR/trace-context/).
Routing and admission keys apply to `Inference.Generate` and `Encoder.Encode`.

---

## Server identity, deployment capacity, and engine roles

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

Every server must populate the following fields.

- `schema_revision` with the exact monotonically increasing contract revision it
  implements. Zero is invalid.
- `minimum_client_revision` with the oldest client revision the server supports.
  A client below this revision must reject the server as incompatible.
- `schema_release` with the full 40-character OpenEngine Git commit used for the schema. Starting with 0.2.1, published servers report the commit pointed to by the signed release tag. Source builds report the commit used to generate their bindings. Older servers can report a 32-character Buf module commit. Clients that pin tested releases should retain the legacy IDs they support and add the Git SHAs of newly tested releases.

See the [Buf module document](../proto/buf.md) for the current wire revision and minimum client revision.

Clients should also define the oldest server revision they support and fail
closed when the advertised revision or release is outside their tested
compatibility range. This makes schema drift visible even while the package
name remains `openengine.v1`.

Discovery response scalars use proto3 `optional` presence. An absent value means
the engine cannot report the value; an explicitly present zero or `false` is a
reported value and must not be replaced with a client default.

Enums grow by appending values. A client encountering an unrecognized enum value
MUST treat it as the enum's UNSPECIFIED/zero case (or ignore the item), never as
an error.

Durations and timestamps use explicit integer units (fields suffixed `_ms` /
`_unix_nanos`) rather than `google.protobuf.Duration`/`Timestamp`, for compact,
language-neutral encoding.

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

Role semantics:

- `AGGREGATED`: accepts normal generation requests and returns tokens.  
- `PREFILL`: accepts prefill requests, builds KV state, emits handoff/session readiness, and does not perform normal decode generation.  
- `DECODE`: accepts decode requests with KV session/handoff metadata and returns generated tokens.  
- `ENCODER`: accepts `Encode` and produces encoded-media references; rejects `Generate`.
- Engines must validate role/request compatibility before acceptance and return a
  non-OK gRPC status on mismatch.

---

## Model identity and capabilities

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

---

## LoRA lifecycle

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

- `lora_id` must be positive.
- `lora_name` must be non-empty.
- `source_path` must be an absolute directory visible to the engine.
- Loading the same ID, name, and path twice is idempotent.
- A conflicting ID, name, or path returns `ALREADY_EXISTS`.
- An unknown adapter returns `NOT_FOUND`.
- A LoRA-disabled engine returns `FAILED_PRECONDITION`.

---

## Generation API

Generation is the core runtime completion primitive. Frontends or gateways may lower OpenAI chat-completion requests into this shape after applying chat templates and tokenization.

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

---

## Media encoding and output ownership

Encoding is a separate unary operation. It prepares engine-owned multimodal
outputs without generating language tokens. The engine's startup configuration
selects its role; no per-request encode-only flag is needed. Prompt context is
optional in the protocol because some outputs depend on prompt placement or
position metadata and others do not.

```protobuf
message EncodedMediaRef {
  reserved 1;
  reserved "reference_format";

  // Engine-serialized reference, including any format/version and validation
  // metadata. Clients forward these bytes unchanged; tensor contents stay external.
  bytes opaque_state = 2;
}

message EncodeRequest {
  string request_id = 1;
  string model = 2;

  // Optional context for prompt-dependent model-input preparation. Each native
  // framework validates whether its configured encoder requires this context.
  oneof input {
    string prompt = 3;
    TokenIds token_ids = 4;
  }

  // Nonempty, ordered media inputs. Context placeholders follow Generate rules.
  repeated MediaItem media = 5;
}

message EncodeResponse {
  string request_id = 1;
  EncodedMediaRef encoded_media = 2;
}

message ReleaseEncodedMediaRequest {
  // Sent to the original producer; never forwarded to an arbitrary encoder.
  EncodedMediaRef encoded_media = 1;
}

// Success acknowledges idempotent release. An active transfer retains its
// buffers until settlement; acknowledgment does not imply immediate reclamation.
message ReleaseEncodedMediaResponse {}
```

### Deployment and compatibility

The initial contract uses explicitly configured, tested encoder and consumer
combinations. Existing discovery reports model identity, health, deployment
role and schema/version information. An encoder-only deployment reports
`ServerInfo.engine_role = ENGINE_ROLE_ENCODER` and rejects `Generate`. There
is no additional encoder-capabilities message or fallback-selection field.

Each native framework validates accepted media, required context, model/input
identity and reference compatibility. Prompt/token context is optional in
OpenEngine; an encoder requiring it rejects its absence. Consumers reject
unsupported reference formats instead of silently ignoring encoded outputs.
Missing context or unsupported media fails Encode; incompatible references fail
Generate. Whether a consumer can encode locally is deployment configuration.

Clients must pin and validate compatible engine builds using a known supported
`schema_release` and test the configured E/P combination. An older Generate
handler might ignore the unknown encoded_media field, so a working Generate
RPC or the old schema revision alone is insufficient proof of support.

Encoder endpoints use the existing model capabilities and load fields. They
advertise only operations they implement and leave unavailable load values absent.

`opaque_state` must be nonempty. The producing engine serializes the complete
reference, including any format/version identifier, locator and validation
metadata. The native consumer interprets it and rejects incompatible references;
sharing a transport such as NIXL does not establish compatibility. The reference
does not carry tensor contents or process-local pointers. The native consumer
also validates model revision, processor configuration and any bound inputs.
Clients, including Dynamo, forward the bytes unchanged without interpreting
their format, model or transport metadata.

Encoding and KV handoff are separate operations. A deployment must validate
that its backend supports composing them into E/P/D; working Encode and KV
RPCs individually do not prove composition.

### Encode and consume

1. Send `EncodeRequest` with a nonempty request ID and model and at least one
   media item. The native encoder validates supported modalities. Prompt and
   token context are mutually exclusive. When context is supplied, ordered media
   follows the same placeholder alignment rules as `Generate`.
2. A successful unary `Encode` returns exactly one `EncodeResponse`, echoing
   the request ID and containing one nonempty `encoded_media` reference. A
   failed operation returns a non-OK gRPC status. There are no generation
   tokens, generation usage, or application-error stream events. The consumer
   reports expanded prompt and generation usage for its own phase.
3. Forward the reference unchanged in `GenerateRequest.encoded_media`. Repeat
   the ordered media and, if supplied to `Encode`, the same input alternative
   and value. If encoding was context-free, the generation prompt may be chosen
   independently. Repeated media equality means equality of modality, selected
   source and its exact value, MIME type, and caller UUID; unknown fields and
   protobuf field order do not affect identity. URLs are not normalized. The
   consumer must validate the reference and bound inputs. Successful consumption
   uses the encoded outputs without fetching or re-encoding the original media.
4. A reference admits at most one atomic consumer claim. Once claimed, it is
   never restored for reuse, even if transfer or inference fails. Validation
   failures before a claim need not consume it. After submitting a consuming
   request, the client must not retry an uncertain outcome with the same
   reference; a new attempt must encode again.
5. In E+PD the combined worker consumes the reference. In E/P/D, P consumes
   it and passes the existing KV handoff to D. `encoded_media` and `kv.session`
   are mutually exclusive. Engines own any additional decode-preparation state
   required by their implementation.

Unary `Encode` failures use gRPC status, including after execution starts:

| Failure | Status |
| --- | --- |
| Invalid media/input or missing context required by the native encoder | `INVALID_ARGUMENT` |
| Unsupported modality, operation, or endpoint role | `UNIMPLEMENTED` |
| Request ID already active in Encode or Generate | `ALREADY_EXISTS` |
| Encoder-output capacity exhausted | `RESOURCE_EXHAUSTED` |
| Temporarily unavailable engine, transport, or media fetch | `UNAVAILABLE` |
| Active encoding aborted | `CANCELLED` |
| RPC deadline exceeded | `DEADLINE_EXCEEDED` |
| Unexpected engine failure | `INTERNAL` |

Generate-side reference failures follow the [standard error transport rules](#standard-errors):
non-OK gRPC status before acceptance, or one terminal `EngineError` after acceptance.
A retry of a consuming request requires a new Encode result, not the old reference.

### Consumer recovery policy

In a configured EPD flow, an encoder-stage failure stops that attempt before
dispatch to P/PD; clients must not forward partially prepared media inputs.
Consumer-side recovery is a separate decision after a successful `Encode`.

If the remote outputs become unavailable, a consumer may recover using valid
local media or embeddings when its engine configuration supports that path.
Media URLs alone do not guarantee recovery: fetching may fail or yield changed
content, and the worker may have no encoder loaded. Any fallback must preserve
the validated model and input identity, including agreement between actual
media and any prompt-dependent preparation metadata. If that identity cannot
be established, local recovery must fail. Malformed, incompatible, or
wrong-input references must be rejected rather than hidden by fallback.
Cancellation is not a reason to start local recovery.

A consumer configured without local encoding, or holding only metadata with
no usable local input, fails the affected request when remote outputs cannot
be obtained. It must not fabricate embeddings or attempt unsupported encoding.
Other requests may continue when the backend remains healthy. Implementations
must document their remote-wait limits and recovery policy; OpenEngine does not
require a particular timeout or add a per-request fallback flag.

Fallback does not settle the failed transfer. Engines must continue to retain
and account for any buffers that an uncertain transfer could still access,
even if local recovery succeeds. Such memory must not be reused as fallback
output storage until safe quiescence is established.

### Cancellation, release, and transfer settlement

`Control.Abort(request_id)` cancels active `Encode` or `Generate` work at the
endpoint serving that request. Active IDs are unique across both operations at
an endpoint, and `Abort(all_requests)` includes both. RPC cancellation and
explicit abort request that execution stop; neither proves native GPU work or
transfer has completed. They do not release a previously returned reference.
If Encode has already completed, Abort follows its normal already-finished
semantics; the returned reference still needs consumption or release.

After learning a reference, the client is responsible for dispatching it to a
consumer or releasing it at its original producer. If delivery to the consumer
fails or is uncertain, the client may release it: release is safe even when it
races a claim. After a successful claim, the backend owns transfer settlement
and reclamation; the client never owns or frees transfer buffers.

`ReleaseEncodedMedia` is mandatory for a producer implementing `Encode`.
It is idempotent. Success prevents any new claim and acknowledges release of
an unclaimed export, or a release request for an already claimed export.
An absent, consumed, expired, or already released reference is also a successful
outcome. A claimed export is never restored, and release never interrupts its
transfer or frees memory still accessible to that transfer. A successful reply
does not promise immediate physical reclamation. Lost release replies may be
retried with the same reference. Malformed or wrong-producer references return
`INVALID_ARGUMENT`; a producer unable to commit release returns a non-OK status.

Before transfer submission, failures can reclaim allocations after proving
that no transfer can access them. After submission, engines must retain source
and destination tensors and registrations until completion or safe quiescence
is established. Cancellation, deadline expiry, transport failure, and lost
success replies are not such proof. An implementation that cannot establish
settlement must retain affected resources and bound further admissions, or
withdraw the worker, until safe teardown. OpenEngine does not prescribe the
engine-to-engine RPC, transfer transport, or a quarantine implementation.

If encoding completes but the client never learns its reference, explicit
release is impossible. Producers must bound outstanding exports and reclaim
unclaimed outputs through documented expiration and shutdown behavior.
Expiration must not free a claimed output during transfer. Cancelling an
`Encode` after its response might have been delivered must not revoke a
reference that a consumer could already be claiming.

Orderly shutdown closes admission, aborts or drains active work, and settles
transfers before destroying the memory they can access. Already accepted
cleanup must survive the caller disconnecting. Health inference probes that
create encoded outputs must release them. The protocol requires these safety
properties, not a particular task, timer, or cancellation implementation.

---

## Disaggregated serving and KV API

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

Prefill flow:

1. Client sends `GenerateRequest` to a `PREFILL` engine, optionally with
   [`encoded_media`](#encode-and-consume) from a separate encoder.
2. Engine returns a `KvSessionRef` in the terminal `PrefillReady` response when
   decode may attach.
3. Engine owns KV session lifetime and cleanup, including finish, abort, shutdown, timeout, and transfer failure paths.
4. An accepted prefill failure produces one terminal `EngineError` instead.

Decode flow:

1. Client sends `GenerateRequest` to a `DECODE` engine with `kv.session` set.
2. Decode engine validates the session and transfer backend.  
3. Decode engine generates tokens.

---

## KV connector and KV events

OpenEngine should support two KV-event modes:

1. **Native OpenEngine stream:** `SubscribeKvEvents` returns envelopes containing
   typed protobuf batches.
2. **Compatibility source discovery:** `GetKvEventSources` advertises existing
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

---

## Health, abort, and shutdown

### Standard gRPC health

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

Before the listener binds, health is unavailable. Once bound, it must remain responsive during initialization and supported blocking operations. The engine determines when initialization or recovery has exhausted its budget and a restart is required. A deliberate pause alone does not fail liveness. Normal queuing, invalid requests, and other errors that do not prevent inference leave health unchanged. The first `Check` or `Watch` response may already be `SERVING`.

For a known service, `Check` and `Watch` report the same current status. `Watch` sends the current status first, then reports subsequent changes; rapid transitions may be coalesced. For an unknown service, `Check` returns `NOT_FOUND` and `Watch` reports `SERVICE_UNKNOWN` as specified by the standard health protocol. A client watching `readiness` treats `NOT_SERVING`, unknown status, stream failure, and stream closure as unavailable, and re-establishes health and engine identity before routing again. Stream silence alone does not imply a broken connection; use bounded transport checks.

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

### Engine shutdown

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

---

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

---

## Standard errors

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
