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
  assert_eq(component.state_count(), 1UL)
  component.activate(0, 0.2)
  let snapshot = component.save_state()
  assert_eq(snapshot.length(), 4)
  component.reset()
  assert_eq(component.get_real(1), 0.0)
  component.restore_state(snapshot)
  assert_eq(component.get_real(1), 2.0)
  assert_eq(component.output_derivative(1, 1), 2.0)
  let (dep_count, dep_independent, dep_kind) = component.first_dependency(1)
  assert_eq(dep_count, 1UL)
  assert_eq(dep_independent, 0)
  assert_eq(dep_kind, 0)
  assert_eq(component.dependency_count(2), 0UL)
  assert_eq(component.directional_derivative(1.5), 3.0)
  assert_eq(component.adjoint_derivative(2.0), 4.0)
  component.set_string(1, "hello")
  assert_eq(component.get_string(1), "hello")
  component.set_binary(1, @utf8.encode("abc"))
  assert_eq(component.get_binary(1).length(), 3)
  component.set_int8(1, -7)
  assert_eq(component.get_int8(1), -7)
  component.set_uint8(1, 200)
  assert_eq(component.get_uint8(1), 200)
  component.set_int16(1, -3000)
  assert_eq(component.get_int16(1), -3000)
  component.set_uint16(1, 60000)
  assert_eq(component.get_uint16(1), 60000)
  component.set_int64(1, -5000000000L)
  assert_eq(component.get_int64(1), -5000000000L)
  component.set_uint32(1, 4000000000)
  assert_eq(component.get_uint32(1), 4000000000)
  component.set_uint64(1, 1234567890123UL)
  assert_eq(component.get_uint64(1), 1234567890123UL)
  component.set_float32(1, 0.5)
  assert_eq(component.get_float32(1), 0.5)
  component.set_boolean(1, true)
  assert_true(component.get_boolean(1))
  component.set_int32(1, -42)
  assert_eq(component.get_int32(1), -42)
  component.set_debug_logging(true)
  component.set_shift_decimal(0, 0.25)
  assert_eq(component.get_shift_decimal(0), 0.25)
  component.set_shift_fraction(0, 3, 4)
  let (shift_value, shift_resolution) = component.get_shift_fraction(0)
  assert_eq(shift_value, 750)
  assert_eq(shift_resolution, 1000)
  component.set_interval_decimal(0, 0.2)
  component.set_interval_fraction(0, 1, 40)
  let (interval_value, interval_resolution, qualifier) = component.get_interval_fraction(
    0,
  )
  assert_eq(interval_value, 25)
  assert_eq(interval_resolution, 1000)
  assert_true(qualifier >= 0)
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
  component.terminate()
}
