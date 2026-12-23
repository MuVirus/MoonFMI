///|
/// End-to-end LS-WASM model exchange: the RK4 master integrates the fixture
/// Dahlquist equation x' = -x, x(0) = 1 through `MeInstance`. The wasm
/// adapter reads/writes continuous states one element at a time, so this
/// also covers `set_continuous_states` and `get_derivatives`.
///
/// Skips silently when the wasmtime runtime or the fixture component is
/// missing, so `moon test` does not depend on either.

///|
fn wasm_me_fixture_ready() -> Bool {
  if @env.get_env_var("MOONFMI_WASMTIME_DLL") is None {
    return false
  }
  let probe = @fs.read_file_to_bytes(
    "tests/fmu-wasm/.cache/build/lswasm-me/lswasm-me.component.wasm",
  ) catch {
    _ => return false
  }
  probe.length() > 0
}

///|
test "the LS-WASM ME fixture runs through the RK4 master" {
  if !wasm_me_fixture_ready() {
    return
  }
  let component = @wasmtime_backend.WasmMeComponent::open(
    path="tests/fmu-wasm/.cache/build/lswasm-me/lswasm-me.component.wasm",
    state_count=1,
    indicator_count=0,
  ) catch {
    @wasmtime_backend.WasmtimeError(message~) => abort(message)
  }
  let instance = @wasmtime_backend.WasmMeInstance::new(component)
  let config = @sim.MeConfig::new(
    start_time=0.0,
    stop_time=1.0,
    step_size=0.1,
    record=[2],
    state_count=1,
    event_indicator_count=0,
  )
  let result = @sim.run_me_simulation(instance.as_me(), config~) catch {
    error => abort(error.message())
  }
  assert_true(result.steps >= 10)
  let values = result.series[0]
  assert_true(values[0] > 0.99 && values[0] < 1.01)
  let last = values[values.length() - 1]
  assert_true(last > 0.36 && last < 0.38)
}
