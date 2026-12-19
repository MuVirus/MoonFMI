// LS-WASM guest: `common.get-version`.

///|
/// FMI 3.0 components answer "3.0" regardless of the patch version they were
/// built against.
pub fn get_version() -> String {
  "3.0"
}
