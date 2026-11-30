<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Third-Party Attributions

This file lists third-party material in this repository, starting with what ships in the `openengine` crate, along with the upstream copyright and license terms required for redistribution. The same notice is in [`NOTICE`](NOTICE) and in the crate's own [`NOTICE`](packages/rust/openengine/NOTICE), which is packaged with every published version.

Third-party crates used as Cargo `[dependencies]` are not vendored into this repository. Their license metadata is published with each crate on crates.io, and `cargo about`, `cargo deny`, or `cargo license` can list the full dependency-tree license set locally. Only material physically present in this tree appears below.

---

## `openengine` - Protocol Buffers `struct.proto` descriptor

### Upstream Material

- **Project:** [Protocol Buffers](https://github.com/protocolbuffers/protobuf)
- **File:** `google/protobuf/struct.proto`
- **Source:** the include directory of the `protoc-bin-vendored` 3.2.0 crate (protoc 31.1), used by `tools/rust-codegen`
- **License:** BSD-3-Clause

Update this section and both `NOTICE` copies when the `protoc-bin-vendored` pin or the set of imported well-known types changes.

### Use in This Repository

`openengine/v1` imports `google.protobuf.Struct`. When `scripts/generate-rust.sh` builds the file descriptor set, protoc includes the descriptor of `struct.proto`, with its documentation comments, so that reflection clients can resolve the imported type. The result is committed as `packages/rust/openengine/src/generated/openengine_descriptor.bin` and published in the crate. The Rust types for `google.protobuf.Struct` come from the `prost-types` dependency and are not copied into this repository.

### Upstream License Text

```text
Copyright 2008 Google Inc.  All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

    * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
    * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

---

## Repository Only - Contributor Covenant

`CODE_OF_CONDUCT.md` is adapted from the [Contributor Covenant](https://www.contributor-covenant.org/), version 2.1, under CC-BY-4.0. The license text is in [`LICENSES/CC-BY-4.0.txt`](LICENSES/CC-BY-4.0.txt), and [`docs/spdx.md`](docs/spdx.md) records the file's attribution header. It is not part of the published crate.
