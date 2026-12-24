//! Embarque le noyau Smalltalk (st/kernel/*.st) dans les binaires (le runtime vient de son objet,
//! st/boot/runtime.sysobj, inclus par `lang::bootobj`) :
//! `st` fonctionne alors hors du dépôt (archives publiées). Recompilé quand ces fichiers changent.

use std::fmt::Write as _;
use std::path::Path;

fn list(dir: &Path, ext: &str) -> Vec<std::path::PathBuf> {
    let mut v: Vec<_> = std::fs::read_dir(dir)
        .unwrap_or_else(|e| panic!("{}: {e}", dir.display()))
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == ext))
        .collect();
    v.sort();
    v
}

fn table(name: &str, files: &[std::path::PathBuf]) -> String {
    let mut s = format!("pub static {name}: &[(&str, &str)] = &[\n");
    for p in files {
        let file = p.file_name().unwrap().to_string_lossy();
        let path = p.canonicalize().unwrap();
        writeln!(s, "    ({file:?}, include_str!({:?})),", path.display().to_string()).unwrap();
    }
    s.push_str("];\n");
    s
}

fn main() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let st = root.join("st");
    let kernel = st.join("kernel");
    println!("cargo:rerun-if-changed={}", kernel.display());
    let mut out = String::from("// généré par build.rs : noyau Smalltalk embarqué\n");
    out.push_str(&table("KERNEL", &list(&kernel, "st")));
    let dest = Path::new(&std::env::var("OUT_DIR").unwrap()).join("embedded.rs");
    std::fs::write(dest, out).unwrap();
    // ressources de la bibliothèque (op Sys RESOURCE) : polices de st/fonts/ et leurs licences
    let fonts = st.join("fonts");
    println!("cargo:rerun-if-changed={}", fonts.display());
    let mut res = String::from("// généré par build.rs : ressources embarquées\npub static RESOURCES: &[(&str, &[u8])] = &[\n");
    let mut files: Vec<_> = ["ttf", "otf", "txt"].iter().flat_map(|e| list(&fonts, e)).collect();
    files.sort();
    for p in files {
        let file = p.file_name().unwrap().to_string_lossy();
        let path = p.canonicalize().unwrap();
        writeln!(res, "    (\"fonts/{file}\", include_bytes!({:?})),", path.display().to_string()).unwrap();
    }
    // paquets du noyau (épique #203) : manifeste lu sans exécution par KernelPackages
    let packages = st.join("packages.st");
    println!("cargo:rerun-if-changed={}", packages.display());
    writeln!(
        res,
        "    (\"packages.st\", include_bytes!({:?})),",
        packages.canonicalize().unwrap().display().to_string()
    )
    .unwrap();
    // recettes d'image livrées (épique #203, étape 2) : lues sans exécution par ImageRecipe
    let recipes = st.join("recipes");
    println!("cargo:rerun-if-changed={}", recipes.display());
    for p in list(&recipes, "st") {
        let file = p.file_name().unwrap().to_string_lossy();
        writeln!(
            res,
            "    (\"recipes/{file}\", include_bytes!({:?})),",
            p.canonicalize().unwrap().display().to_string()
        )
        .unwrap();
    }
    res.push_str("];\n");
    std::fs::write(Path::new(&std::env::var("OUT_DIR").unwrap()).join("resources.rs"), res).unwrap();
}
