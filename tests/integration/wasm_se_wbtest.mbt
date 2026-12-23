///|
/// End-to-end LS-WASM scheduled execution: the clock scheduler drives the
/// fixture counter partition, records its real output and closes the
/// component through `SeInstance::finish`.
///
/// Skips silently when the wasmtime runtime or the fixture component is
/// missing, so `moon test` does not depend on either.

///|
fn wasm_se_fixture_ready() -> Bool {
  if @env.get_env_var("MOONFMI_WASMTIME_DLL") is None {
    return false
  }
  let probe = @fs.read_file_to_bytes(
    "tests/fmu-wasm/.cache/build/lswasm-se/lswasm-se.component.wasm",
  ) catch {
    _ => return false
  }
  probe.length() > 0
}

///|
test "the LS-WASM SE fixture runs through the clock scheduler" {
  if !wasm_se_fixture_ready() {
    return
  }
  let component = @wasmtime_backend.WasmSeComponent::open(
    path="tests/fmu-wasm/.cache/build/lswasm-se/lswasm-se.component.wasm",
  ) catch {
    @wasmtime_backend.WasmtimeError(message~) => abort(message)
  }
  let instance = @wasmtime_backend.WasmSeInstance::new(component)
  instance.component().set_float64_values([40], [1.5, 2.5, 3.5])
  let baked = instance.as_se().read_real_values(40, 3) catch {
      error => abort(error.message())
    }
  assert_eq(baked, [1.5, 2.5, 3.5])
  let clocks = [@sim.SeClockInfo::new(value_reference=0, period=Some(0.2))]
  let config = @sim.SeConfig::new(
    start_time=0.0,
    stop_time=1.0,
    step_size=0.2,
    record=[1],
  )
  let result = @sim.run_se_simulation(instance.as_se(), clocks~, config~) catch {
    error => abort(error.message())
  }
  assert_eq(result.steps, 5)
  assert_eq(result.events, 5)
  assert_eq(result.series[0][0], 1.0)
  assert_eq(result.series[0][4], 5.0)
  assert_eq(result.series[0][5], 5.0)
}
