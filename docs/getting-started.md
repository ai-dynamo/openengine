<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Getting started

[Documentation](README.md) / Getting started

This page takes you from a clone of the repository to a working OpenEngine
call. You generate bindings from the schema, run a toy engine, and call it
from a client.

> [!NOTE]
> OpenEngine is pre-adoption, and no production engine serves it today. This
> page uses a toy engine that echoes the prompt. It shows the shape of the
> contract and skips most of what a real engine must do, so do not use it as
> a reference implementation.

## Before you start

You need Git and Python 3.9 or later. Two tools are optional:

- [Buf](https://buf.build/docs/cli/installation/), to validate the schema.
- Rust 1.88 or later, for the Rust client in step 6.

## 1. Get the schema

```bash
git clone https://github.com/ai-dynamo/openengine.git
cd openengine
```

The schema is the set of `.proto` files in
[`proto/openengine/v1/`](../proto/openengine/v1/). If you installed Buf, check
that the schema builds:

```bash
buf build
buf lint
```

## 2. Generate bindings

Run the commands in steps 2 to 4 from the repository root. This step puts the
generated Python code in an untracked `try/` directory.

```bash
python3 -m venv try/venv
source try/venv/bin/activate
pip install grpcio grpcio-tools

mkdir -p try/gen
python -m grpc_tools.protoc -I proto \
  --python_out=try/gen --grpc_python_out=try/gen \
  proto/openengine/v1/*.proto
export PYTHONPATH=try/gen
```

Compile every `.proto` file in the directory. `openengine.proto` holds only
the service declarations, and the other files hold its messages.

For other languages, generate bindings with Buf from the published module.
See [Consume from Buf](../README.md#consume-from-buf). Rust has a published
crate, which step 6 uses.

## 3. Run a toy engine

Save this file as `try/toy_engine.py`. It serves three RPCs: `GetServerInfo`,
`GetModelInfo`, and `Generate`.

```python
"""A toy OpenEngine server. It echoes the prompt back one word at a time."""

import subprocess
from concurrent import futures

import grpc
from openengine.v1 import generation_pb2 as gen
from openengine.v1 import model_pb2, server_pb2
from openengine.v1 import openengine_pb2_grpc as rpc

# A source build reports the commit that its bindings were generated from.
SCHEMA_RELEASE = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()


class Control(rpc.ControlServicer):
    def GetServerInfo(self, request, context):
        return server_pb2.ServerInfo(
            engine_name="toy",
            engine_version="0.0.1",
            engine_role=server_pb2.ENGINE_ROLE_AGGREGATED,
            instance_id="toy-1",
            supported_models=["echo"],
            schema_revision=1,
            minimum_client_revision=1,
            schema_release=SCHEMA_RELEASE,
        )

    def GetModelInfo(self, request, context):
        if request.model != "echo":
            context.abort(grpc.StatusCode.NOT_FOUND, f"unknown model {request.model!r}")
        return model_pb2.ModelInfo(
            model_id="echo",
            served_model_name="echo",
            supports_text_input=True,
            supports_token_ids_input=False,
        )


class Inference(rpc.InferenceServicer):
    def Generate(self, request, context):
        # A failure before acceptance is a gRPC status, not a stream event.
        if request.WhichOneof("input") != "prompt":
            context.abort(grpc.StatusCode.INVALID_ARGUMENT, "the toy engine accepts a text prompt only")

        words = request.prompt.split()
        for token_id, word in enumerate(words):
            # Each TokenOutput carries new tokens and new text only.
            yield gen.GenerateResponse(
                request_id=request.request_id,
                token=gen.TokenOutput(
                    output_index=0,
                    tokens=[gen.TokenInfo(token_id=token_id, token=word)],
                    text=word + " ",
                ),
            )

        # The final response carries the usage for the whole request.
        yield gen.GenerateResponse(
            request_id=request.request_id,
            finished=gen.GenerationFinished(
                output_index=0,
                reason=gen.FINISH_REASON_STOP,
                stop_match=gen.StopMatch(eos_token_id=0),
            ),
            usage=gen.Usage(
                prompt_tokens=len(words),
                completion_tokens=len(words),
                total_tokens=2 * len(words),
            ),
        )


server = grpc.server(futures.ThreadPoolExecutor(max_workers=4))
rpc.add_ControlServicer_to_server(Control(), server)
rpc.add_InferenceServicer_to_server(Inference(), server)
server.add_insecure_port("localhost:50051")
server.start()
print("toy engine listening on localhost:50051", flush=True)
server.wait_for_termination()
```

Start it:

```bash
python try/toy_engine.py
```

A real engine must do more than this. For example, it must serve the standard
gRPC health service and validate the request metadata.
[Implement an engine](guides/engine.md) has the full checklist.

## 4. Call it from a client

Save this file as `try/client.py`.

```python
"""A minimal OpenEngine client. It discovers the engine, then streams one generation."""

import sys
import uuid

import grpc
from openengine.v1 import generation_pb2 as gen
from openengine.v1 import model_pb2, server_pb2
from openengine.v1 import openengine_pb2_grpc as rpc

CLIENT_REVISION = 1  # The schema revision of these bindings.
TESTED_SERVER_REVISIONS = {1}  # The server revisions this client was tested with.

with grpc.insecure_channel("localhost:50051") as channel:
    control = rpc.ControlStub(channel)
    inference = rpc.InferenceStub(channel)

    # 1. Discover the engine. Fail closed on an incompatible contract.
    server = control.GetServerInfo(server_pb2.GetServerInfoRequest())
    if CLIENT_REVISION < server.minimum_client_revision:
        sys.exit(f"the server needs client revision {server.minimum_client_revision} or later")
    if server.schema_revision not in TESTED_SERVER_REVISIONS:
        sys.exit(f"untested server schema revision {server.schema_revision}")
    print(f"engine: {server.engine_name} {server.engine_version}, release {server.schema_release[:12]}")

    # 2. Read the model capabilities. An absent field means "not reported".
    model = control.GetModelInfo(model_pb2.GetModelInfoRequest(model=server.supported_models[0]))
    if model.HasField("supports_text_input") and not model.supports_text_input:
        sys.exit(f"{model.served_model_name} does not accept text input")

    # 3. Generate. The response is always a stream of events.
    request = gen.GenerateRequest(
        request_id=str(uuid.uuid4()),
        model=model.served_model_name,
        prompt="hello from OpenEngine",
        stopping=gen.StoppingOptions(max_tokens=32),
    )
    for response in inference.Generate(request):
        event = response.WhichOneof("event")
        if event == "token":
            print(response.token.text, end="", flush=True)
        elif event == "finished":
            print(f"\nfinished: {gen.FinishReason.Name(response.finished.reason)}")
        elif event == "error":
            sys.exit(f"\nengine error: {response.error.message}")
        if response.HasField("usage"):
            print(f"usage: {response.usage.total_tokens} tokens")
```

Open a second terminal in the repository root and run the client:

```bash
source try/venv/bin/activate
export PYTHONPATH=try/gen
python try/client.py
```

The output looks like this. The release value is the commit of your clone.

```text
engine: toy 0.0.1, release 0166d57b0601
hello from OpenEngine
finished: FINISH_REASON_STOP
usage: 6 tokens
```

## 5. What happened

The client made two discovery calls and one streaming call.

![The calls that the quickstart client makes to the toy engine](assets/diagrams/quickstart-sequence.svg)

| Step in the client | Idea | Read more |
| --- | --- | --- |
| The revision check | A client fails closed when the contract is outside the range it was tested with. | [Versioning and compatibility](versioning.md) |
| `HasField("supports_text_input")` | An absent field means "not reported", which is different from `false`. | [Conventions](api.md#conventions) |
| The event loop | A stream is a sequence of events that ends with one terminal event. | [Generation](api/generation.md#stream-events-and-termination) |
| `usage` on the last response | Usage is cumulative and is set only on the final response. | [Generation](api/generation.md#stream-events-and-termination) |

To see a failure before acceptance, replace `prompt="hello from OpenEngine"`
in `try/client.py` with `token_ids=gen.TokenIds(ids=[1])`. The toy engine
rejects the request, so `Generate` fails with the gRPC status
`INVALID_ARGUMENT`, and the stream carries no event.
[Errors](api/errors.md) explains the two failure transports.

## 6. Use the Rust crate

The `openengine` crate has generated Prost messages and Tonic bindings. A
consumer build does not run Buf or `protoc`.

Create the project outside the clone. The repository root is a Cargo
workspace, so a project inside it joins the workspace and uses the local crate
instead of the published one.

```bash
cd ..
cargo new openengine-client
cd openengine-client
cargo add openengine tonic@0.14
cargo add tokio --features macros,rt-multi-thread
```

Put this code in `src/main.rs`. With the toy engine still running, `cargo run`
prints the same generation.

```rust
use openengine::v1::{
    control_client::ControlClient, generate_request::Input, generate_response::Event,
    inference_client::InferenceClient, GenerateRequest, GetServerInfoRequest,
};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let channel = tonic::transport::Channel::from_static("http://localhost:50051")
        .connect()
        .await?;
    let mut control = ControlClient::new(channel.clone());
    let mut inference = InferenceClient::new(channel);

    let server = control.get_server_info(GetServerInfoRequest {}).await?.into_inner();
    if openengine::SCHEMA_REVISION < server.minimum_client_revision {
        return Err("the server needs a newer client revision".into());
    }
    println!("engine: {} {}", server.engine_name, server.engine_version);

    let request = GenerateRequest {
        request_id: "example-1".into(),
        // The toy engine serves one model under one name. A full client sends
        // `served_model_name` from `GetModelInfo`, as the Python client does.
        model: server.supported_models[0].clone(),
        input: Some(Input::Prompt("hello from OpenEngine".into())),
        ..Default::default()
    };
    let mut stream = inference.generate(request).await?.into_inner();
    while let Some(response) = stream.message().await? {
        match response.event {
            Some(Event::Token(token)) => print!("{}", token.text),
            Some(Event::Finished(finished)) => println!("\nfinished: {:?}", finished.reason()),
            Some(Event::Error(error)) => return Err(error.message.into()),
            _ => {}
        }
    }
    Ok(())
}
```

## Clean up

Stop the toy engine with Ctrl+C. Then remove the untracked directory from the
repository root:

```bash
deactivate
rm -rf try
```

If you did step 6, also delete the `openengine-client` directory next to the
clone.

## Next steps

- [Concepts](concepts.md), if you skipped it, for roles, topologies, and the
  failure model.
- [Integrate a client](guides/client.md), to build a client that handles
  capabilities, failures, cancellation, health, and load.
- [Implement an engine](guides/engine.md), to put OpenEngine in front of an
  engine.
- [API reference](api.md), for every RPC and field.
