// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: Apache-2.0

use std::env;
use std::error::Error;
use std::fs;
use std::path::PathBuf;

const SPDX_HEADER: &str = "// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.\n// SPDX-License-Identifier: Apache-2.0\n\n";

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = env::args_os().skip(1).map(PathBuf::from);
    let repository = args.next().ok_or("missing repository directory")?;
    let proto_root = args.next().ok_or("missing schema directory")?;
    let package_root = proto_root.join("openengine/v1");
    let output = repository.join("packages/rust/openengine/src/generated");

    fs::create_dir_all(&output)?;

    let mut protos = fs::read_dir(&package_root)?
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|path| {
            path.extension()
                .is_some_and(|extension| extension == "proto")
        })
        .collect::<Vec<_>>();
    protos.sort();

    let mut prost = tonic_prost_build::Config::new();
    prost.protoc_executable(protoc_bin_vendored::protoc_bin_path()?);
    let protobuf_include = protoc_bin_vendored::include_path()?;

    tonic_prost_build::configure()
        .build_client(true)
        .build_server(true)
        .file_descriptor_set_path(output.join("openengine_descriptor.bin"))
        .out_dir(&output)
        .compile_with_config(prost, &protos, &[proto_root, protobuf_include])?;

    let bindings = output.join("openengine.v1.rs");
    let generated = fs::read_to_string(&bindings)?;
    fs::write(bindings, format!("{SPDX_HEADER}{generated}"))?;

    Ok(())
}
