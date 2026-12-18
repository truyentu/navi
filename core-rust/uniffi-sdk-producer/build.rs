#![forbid(unsafe_code)]

fn main() {
    uniffi_build::generate_scaffolding_for_crate(
        "../../contracts/uniffi/navi_core.udl",
        "navi_core",
    )
    .expect("failed to generate UniFFI scaffolding from contracts/uniffi/navi_core.udl");
}
