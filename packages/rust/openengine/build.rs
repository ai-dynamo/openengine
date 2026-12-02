// SPDX-FileCopyrightText: Copyright (c) 2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
// SPDX-License-Identifier: Apache-2.0

use serde_json::Value;
use std::{env, error::Error, fs, path::PathBuf, process::Command};

fn git(args: &[&str]) -> Result<String, Box<dyn Error>> {
    let output = Command::new("git").args(args).output()?;
    if !output.status.success() {
        return Err("cannot resolve OpenEngine source revision".into());
    }
    Ok(String::from_utf8(output.stdout)?.trim().to_owned())
}

fn source_commit() -> Result<String, Box<dyn Error>> {
    // Cargo archives carry the source identity even outside a Git checkout.
    if let Ok(data) = fs::read(".cargo_vcs_info.json") {
        let info: Value = serde_json::from_slice(&data)?;
        return Ok(info["git"]["sha1"]
            .as_str()
            .ok_or("missing Cargo Git SHA")?
            .to_owned());
    }
    for path in ["HEAD", "packed-refs"] {
        let path = git(&["rev-parse", "--git-path", path])?;
        if std::path::Path::new(&path).exists() {
            println!("cargo:rerun-if-changed={path}");
        }
    }
    if let Ok(branch) = git(&["symbolic-ref", "-q", "HEAD"]) {
        let path = git(&["rev-parse", "--git-path", &branch])?;
        println!("cargo:rerun-if-changed={path}");
    }
    git(&["rev-parse", "HEAD"])
}

fn main() -> Result<(), Box<dyn Error>> {
    println!("cargo:rerun-if-changed=schema-release.json");
    let metadata: Value = serde_json::from_slice(&fs::read("schema-release.json")?)?;
    let revision = metadata["schema_revision"]
        .as_u64()
        .ok_or("missing schema revision")?;
    let id = match metadata.get("schema_release") {
        Some(value) => value.as_str().ok_or("invalid schema release")?.to_owned(),
        // Git substitutes the commit in source tarballs via .gitattributes.
        None => match metadata["schema_git_commit"].as_str() {
            Some(sha) if sha.len() == 40 => sha.to_owned(),
            _ => source_commit()?,
        },
    };
    if revision == 0
        || revision > u32::MAX.into()
        || !matches!(id.len(), 32 | 40)
        || !id
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    {
        return Err("invalid schema identity".into());
    }
    let out = PathBuf::from(env::var_os("OUT_DIR").ok_or("missing OUT_DIR")?);
    fs::write(out.join("schema.rs"), format!(
        "/// Revision of the wire contract.\npub const SCHEMA_REVISION: u32 = {revision};\n\n\
         /// Immutable BSR commit, or the source commit for unpublished builds.\npub const SCHEMA_RELEASE: &str = {id:?};\n"
    ))?;
    Ok(())
}
