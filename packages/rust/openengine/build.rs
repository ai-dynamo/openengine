// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: Apache-2.0

use serde_json::Value;
use std::{env, error::Error, fs, path::PathBuf};

fn main() -> Result<(), Box<dyn Error>> {
    println!("cargo:rerun-if-changed=schema-release.json");
    let metadata: Value = serde_json::from_slice(&fs::read("schema-release.json")?)?;
    let revision = metadata["schema_revision"]
        .as_u64()
        .ok_or("missing schema revision")?;
    let id = metadata["schema_git_commit"]
        .as_str()
        .ok_or("missing schema Git commit")?;
    if revision == 0
        || revision > u32::MAX.into()
        || id.len() != 40
        || !id
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    {
        return Err("invalid schema identity".into());
    }
    let out = PathBuf::from(env::var_os("OUT_DIR").ok_or("missing OUT_DIR")?);
    fs::write(out.join("schema.rs"), format!(
        "/// Revision of the wire contract.\npub const SCHEMA_REVISION: u32 = {revision};\n\n\
         /// OpenEngine Git commit identifying the schema.\npub const SCHEMA_RELEASE: &str = {id:?};\n"
    ))?;
    Ok(())
}
