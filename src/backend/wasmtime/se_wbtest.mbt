///|
/// Drives the LS-WASM counter SE component produced by
/// `node tests/fmu-wasm/run.mjs build-lswasm-se`.
///
/// Skips silently when the component or the wasmtime runtime is missing.
test "wasmtime drives the LS-WASM counter SE component" {
  let component = "tests/fmu-wasm/.cache/build/lswasm-se/lswasm-se.component.wasm"
  let opened = Some(WasmSeComponent::open(path=component)) catch {
    WasmtimeError(message~) =>
      if message.contains("not found") ||
        message.contains("could not be opened") {
        return
      } else {
        abort(message)
      }
  }
  let component = match opened {
    Some(handle) => handle
    None => return
  }
  defer component.close()
  component.initialize(0.0, 1.0)
  assert_eq(component.get_real(1), 0.0)
  component.activate(0, 0.1)
  assert_eq(component.get_real(1), 1.0)
  component.set_clock(0, true)
  assert_true(component.get_clock(0))
  match component.interval(0) {
    Some((interval, _qualifier)) => assert_true(interval > 0.0)
    None => abort("interval(0) reported NotYetKnown")
  }
  let (clock_updates, locks, unlocks) = component.callback_counts()
  assert_true(clock_updates >= 1)
  assert_true(locks >= 1)
  assert_true(unlocks >= 1)
  component.set_debug_logging(true)
  component.enter_configuration()
  component.exit_configuration()
  component.enter_event_mode()
  let info = component.update_discrete_states()
  assert_false(info.new_discrete_states_needed)
  assert_false(info.terminate_simulation)
  assert_false(info.next_event_time_defined)
  component.evaluate_discrete_states()
  component.reset()
  assert_eq(component.get_real(1), 0.0)
  component.set_shift_decimal(0, 0.05)
  assert_eq(component.get_shift_decimal(0), 0.05)
  component.set_shift_fraction(0, 1, 20)
  let (shift_value, shift_resolution) = component.get_shift_fraction(0)
  assert_eq(shift_value, 1)
  assert_eq(shift_resolution, 20)
  component.set_interval_decimal(0, 0.2)
  match component.interval(0) {
    Some((interval, _qualifier)) => assert_eq(interval, 0.2)
    None => abort("interval(0) reported NotYetKnown after set-interval-decimal")
  }
  component.terminate()
}
