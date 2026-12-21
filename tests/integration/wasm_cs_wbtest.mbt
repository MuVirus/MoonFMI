///|
/// End-to-end LS-WASM co-simulation: the official Reference-FMUs wasm
/// component is driven through `moonfmi simulate --backend wasm`.
///
/// The component embeds `fmi:fmi3/co-simulation@3.0.0` and validates the
/// `instantiationToken` argument against its model description, so this is
/// also the regression test for passing the model's token into
/// `instantiate-co-simulation`.
/// Skips silently when the wasmtime runtime or the corpus FMU is missing, so
/// `moon test` does not depend on either.

///|
fn wasm_cs_corpus_ready() -> Bool {
  if @env.get_env_var("MOONFMI_WASMTIME_DLL") is None {
    return false
  }
  let probe = @fs.read_file_to_bytes("tests/data/.cache/fmi3/Feedthrough.fmu") catch {
    _ => return false
  }
  probe.length() > 0
}

///|
test "the reference wasm CS component instantiates and steps" {
  if !wasm_cs_corpus_ready() {
    return
  }
  let output = "tests/data/.cache/wasm-cs.out.csv"
  let code = @cli.run(
    [
      "simulate", "tests/data/.cache/fmi3/Feedthrough.fmu", "--backend", "wasm",
      "--stop-time", "0.02", "--step-size", "0.01", "--output", output,
    ],
    path => @fs.read_file_to_bytes(path) catch { _ => b"" },
  )
  assert_eq(code, 0)
  let csv = @fs.read_file_to_string(output) catch { _ => "" }
  assert_true(csv.contains("Float64_continuous_output"))
  assert_true(csv.contains("0.02"))
}
