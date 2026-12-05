<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
-->

# Contributing to OpenEngine

Thank you for your interest in OpenEngine. We welcome bug reports, feedback on
the API design, and pull requests.

OpenEngine is an experimental, pre-adoption protocol. The files under
`proto/openengine/v1/` are the canonical wire contract and the single source of
truth. Until an external consumer adopts it, the schema may remove or renumber
fields to stay minimal. After external adoption, changes within `openengine.v1`
will be additive. Please open an issue to discuss protocol changes before
sending a PR.

For bugs, feedback, and design questions, open a
[GitHub issue](https://github.com/ai-dynamo/openengine/issues). Open pull
requests against `main`, and keep each one to one logical change.

## Development checks

Run Buf when editing the schema under `proto/openengine/v1/`.

```bash
buf build
buf lint
```

When the wire revision changes, update its declaration in [the Buf module document](proto/buf.md) with the protocol change. After merge, run `./scripts/generate-rust.sh --refresh` to adopt that schema in the Rust bindings. Release preparation runs this for you. Run these checks from a clean checkout.

```bash
./scripts/check-generated.sh

cargo check --locked --workspace --all-targets
cargo test --locked --package openengine
cargo clippy --locked --workspace --all-targets -- -D warnings
cargo doc --locked --no-deps --package openengine
cargo package --locked --package openengine
```

## Documentation

The [documentation index](docs/README.md) lists every page. The pages have
three layers:

| Layer | Pages | Content |
| --- | --- | --- |
| Learn | `docs/motivation.md`, `docs/concepts.md`, `docs/getting-started.md` | Explanations and a runnable example |
| Guides | `docs/guides/` | Task-ordered steps that link to the reference |
| Reference | `docs/api.md`, `docs/api/`, `docs/versioning.md` | The rules. Each schema file has one matching page, and `docs/api.md` covers `openengine.proto`. |

Follow these rules when you change the docs:

- When you change a `.proto` file, update its reference page in the same pull
  request. [The schema README](proto/openengine/v1/README.md) maps each file to
  its page.
- State a rule once, in the reference. Guides and concept pages summarize the
  rule and link to it.
- Put diagrams in `docs/assets/diagrams/` as SVG files. Reuse the style block
  of an existing file, so that every diagram has the same look and follows the
  light or dark color scheme of the reader. Give each image alt text, and
  describe the diagram in the text near it.
- Every Markdown file and every SVG file starts with the SPDX header. See
  [SPDX headers](docs/spdx.md).

Check Markdown before you open a pull request. CI also checks links.

```bash
npx --yes markdownlint-cli2@0.23.0 "**/*.md"
```

## Signing your work

We require that all contributors "sign off" on their commits. This certifies that
you wrote the contribution, or otherwise have the right to submit it under the
project's [Apache 2.0 license](LICENSE).

Any contribution containing commits that are not signed off will not be accepted.

To sign off on a commit, use the `--signoff` (or `-s`) option when committing:

```bash
git commit -s -m "Add a concise, descriptive message."
```

This appends the following to your commit message:

```text
Signed-off-by: Your Name <your@email.com>
```

Use your real name (no pseudonyms or anonymous contributions) and an email that
matches your commit author address. By signing off, you agree to the Developer
Certificate of Origin (DCO), reproduced in full below.

```text
Developer Certificate of Origin
Version 1.1

Copyright (C) 2004, 2006 The Linux Foundation and its contributors.
1 Letterman Drive
Suite D4700
San Francisco, CA, 94129

Everyone is permitted to copy and distribute verbatim copies of this
license document, but changing it is not allowed.


Developer's Certificate of Origin 1.1

By making a contribution to this project, I certify that:

(a) The contribution was created in whole or in part by me and I
    have the right to submit it under the open source license
    indicated in the file; or

(b) The contribution is based upon previous work that, to the best
    of my knowledge, is covered under an appropriate open source
    license and I have the right under that license to submit that
    work with modifications, whether created in whole or in part
    by me, under the same open source license (unless I am
    permitted to submit under a different license), as indicated
    in the file; or

(c) The contribution was provided directly to me by some other
    person who certified (a), (b) or (c) and I have not modified
    it.

(d) I understand and agree that this project and the contribution
    are public and that a record of the contribution (including all
    personal information I submit with it, including my sign-off) is
    maintained indefinitely and may be redistributed consistent with
    this project or the open source license(s) involved.
```

By contributing, you agree that your contributions will be licensed under the
[Apache 2.0 License](LICENSE).
