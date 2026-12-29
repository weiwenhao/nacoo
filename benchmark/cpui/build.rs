//! Compiles the system layer, `../../native`, and links it with what it needs of macOS.

use std::path::{Path, PathBuf};
use std::process::Command;
use std::{env, fs};

const FRAMEWORKS: [&str; 13] = [
    "AppKit",
    "QuartzCore",
    "CoreText",
    "ImageIO",
    "UniformTypeIdentifiers",
    "Carbon",
    "CoreAudio",
    "ApplicationServices",
    "ServiceManagement",
    "IOKit",
    "IOSurface",
    "Metal",
    "QuickLookThumbnailing",
];

const FLAGS: [&str; 6] = [
    "-c",
    "-O2",
    "-fobjc-arc",
    "-mmacosx-version-min=14.0",
    "-Wall",
    "-Wno-unguarded-availability-new",
];

fn main() {
    let native = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../native");
    let out = PathBuf::from(env::var_os("OUT_DIR").expect("cargo sets OUT_DIR"));
    let mut sources: Vec<PathBuf> = fs::read_dir(&native)
        .expect("native/ is at the top of the repository")
        .filter_map(|entry| Some(entry.ok()?.path()))
        .filter(|path| path.extension().is_some_and(|e| e == "m"))
        .collect();
    sources.sort();

    let objects: Vec<PathBuf> = sources
        .iter()
        .map(|source| out.join(source.file_name().unwrap()).with_extension("o"))
        .collect();
    let compilers: Vec<_> = sources
        .iter()
        .zip(&objects)
        .map(|(source, object)| {
            // From the folder of the sources, which name the data they take in relative to it.
            let mut clang = Command::new("clang");
            clang.current_dir(&native).args(FLAGS).arg("-o").arg(object).arg(source);
            clang.spawn().expect("clang comes with Xcode's tools")
        })
        .collect();
    for (mut compiler, source) in compilers.into_iter().zip(&sources) {
        let ended = compiler.wait().expect("clang runs");
        assert!(ended.success(), "{} does not compile", source.display());
        println!("cargo:rerun-if-changed={}", source.display());
    }

    let library = out.join("libmac.a");
    let _ = fs::remove_file(&library);
    let archived = Command::new("ar").arg("rcs").arg(&library).args(&objects).status();
    assert!(archived.is_ok_and(|status| status.success()), "ar failed");

    println!("cargo:rustc-link-search=native={}", out.display());
    println!("cargo:rustc-link-lib=static=mac");
    println!("cargo:rustc-link-lib=compression");
    for framework in FRAMEWORKS {
        println!("cargo:rustc-link-lib=framework={framework}");
    }
    for beside in ["mac.h", "mac_in.h", "../data"] {
        println!("cargo:rerun-if-changed={}", native.join(beside).display());
    }
}
