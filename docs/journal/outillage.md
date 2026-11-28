# Outillage : commandes, CI et publication

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

## VM à pile en Rust — contexte projet

Crate `vm` (edition 2024), dépendances : `memmap2`, `libc`, pour le réseau TLS `rustls` (ring), `ring`, `rcgen`, et pour le JIT `cranelift-codegen`, `-frontend`, `-jit`, `-module`, `-native` (0.131 : dernière version pour Rust 1.92 ; licences Apache-2.0 WITH LLVM-exception et Zlib autorisées dans `deny.toml`). Langue de travail : français.

## Commandes
- `cargo test` : tout tester (unitaires, intégration, doctest)
- `cargo clippy --all-targets` : doit rester sans warning
- `cargo run` : démo (factorielle de 10)
- `cargo fmt` : formatage (`rustfmt.toml` : 140 colonnes), vérifié par la CI (`cargo fmt --all --check`)
- `./bench/check.sh` : bancs comparés à `bench/baseline.txt` (échec au-delà de `BENCH_THRESHOLD` %, 3 par défaut) ; `--update` après une amélioration voulue ou un changement accepté
- `cargo deny check` : audit des dépendances (`deny.toml` : RustSec, licences autorisées, sources)
- `cargo check --target wasm32-unknown-unknown --no-default-features` (et `cargo clippy` de même) : la bibliothèque sans la feature `native` (plan WASM), vérifiée par la CI (job `wasm`)

## CI et publication (`.github/`, rien n'est poussé automatiquement)
- `workflows/ci.yml` (push sur master, PR) : fmt, clippy `-D warnings`, build release Linux + macOS (binaires en artefacts), tests `--release` Linux + macOS (macOS en `continue-on-error` tant qu'il n'a pas été vu passer), bancs (`bench/check.sh`).
- `workflows/audit.yml` : cargo-deny chaque lundi et à chaque changement de `Cargo.toml`/`Cargo.lock`/`deny.toml` (les vulnérabilités ne bloquent pas les autres vérifications).
- `workflows/release.yml` : étiquette `v*` → archives `vm-vX-cible.tar.gz` (vm, lisp, st, `docs/`, README.md, AGENTS.md) pour linux-x86_64, linux-aarch64, macos-arm64 + `SHA256SUMS`, release GitHub. `st` embarque runtime et noyau (`build.rs` → `OUT_DIR/embedded.rs`, `RUNTIME`/`KERNEL`) : il marche hors du dépôt (`--kernel DIR` pour un autre noyau).
- `dependabot.yml` : crates (groupe TLS) et actions, chaque semaine. La crate a `publish = false`.
