<!--
SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
SPDX-License-Identifier: Apache-2.0
-->

# Versioning and compatibility

[Documentation](README.md) / Versioning and compatibility

OpenEngine is identified by a package name, a schema revision, a schema
release, release tags, and a Buf commit. This page says what each one names,
where to find it, and how a client uses it.

## The identifiers

| Identifier | Example | Names | Where to find it |
| --- | --- | --- | --- |
| Protobuf package | `openengine.v1` | The API namespace. It stays the same while the contract changes. | Every `.proto` file |
| Schema revision | `1` | The contract revision that a server implements | `ServerInfo.schema_revision`, the [Buf module document](../proto/buf.md) |
| Minimum client revision | `1` | The oldest client revision that a server supports | `ServerInfo.minimum_client_revision` |
| Schema release | A 40-character Git commit | The exact schema that a server or a binding was built from | `ServerInfo.schema_release`, the Rust constant `SCHEMA_RELEASE` |
| Release tag | `openengine-v0.2.2` | One signed release of the schema and the Rust crate | [Release tags](https://github.com/ai-dynamo/openengine/tags) |
| BSR commit | A 32-character Buf commit | An immutable copy of the schema in the Buf Schema Registry | [Release identifiers](../README.md#release-identifiers) |

Two older forms still appear. Schema-only releases before 0.2.1 used the tag
form `vX.Y.Z`, and a server built from an older release can report a Buf
module commit in `schema_release` instead of a Git commit.

## How one release produces its artifacts

Starting with 0.2.1, one signed tag identifies the commit for both the schema
and the Rust crate.

![How one signed tag produces the Rust crate, the Buf label, and the reported schema release](assets/diagrams/release-artifacts.svg)

A source build reports the commit that its bindings were generated from.
[Releasing](../RELEASING.md) describes the process for maintainers.

## Check compatibility in a client

The package name does not change when the contract changes. A client reads
the revision fields from `GetServerInfo` and fails closed.

1. Reject the server if the client revision is below
   `minimum_client_revision`.
2. Reject the server if `schema_revision` is outside the range that the
   client was tested with.
3. If the client pins tested releases, reject a `schema_release` that is not
   in its list. Keep the legacy Buf commit IDs that the client still
   supports, and add the Git commit of each newly tested release.

[Integrate a client](guides/client.md#connect-and-check-compatibility) shows
these checks as a diagram. The rule is in
[Server identity](api/server.md#required-identity-and-compatibility-fields).

## Pin a release

A Buf dependency or a `buf generate` input pins the immutable BSR commit in
[Release identifiers](../README.md#release-identifiers); a release label is
for discovery only. A Rust project pins the `openengine` crate version in
`Cargo.toml`. A build from source pins the Git commit or the signed release
tag.

## What can change

OpenEngine is experimental and pre-adoption. While the contract is at schema
revision `1`, it can make direct breaking changes, and fields can be removed
or renumbered to keep the schema minimal. After an external consumer adopts
the protocol, changes within `openengine.v1` will be additive. Enums grow by
appending values, and a client treats an unknown enum value as the
`UNSPECIFIED` value of that enum.

Because the revision can stay at `1` across a breaking change today, pin and
test by `schema_release` when you need an exact contract.

[Contributing](../CONTRIBUTING.md) describes how to propose a protocol change.
