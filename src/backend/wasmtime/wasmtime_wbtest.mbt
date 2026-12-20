///|
/// Drives the LS-WASM Adder component produced by
/// `node tests/fmu-wasm/run.mjs build-lswasm`.
///
/// Skips silently when either the component or the wasmtime runtime is
/// missing: neither is part of the repository or of `moon test`'s
/// prerequisites. Set `MOONFMI_WASMTIME_DLL` to a wasmtime shared library to
/// run it locally.
test "wasmtime drives the LS-WASM Adder component" {
  let component = "tests/fmu-wasm/.cache/build/lswasm/lswasm.component.wasm"
  let logs : Array[String] = []
  let opened = Some(
    WasmComponent::open(
      path=component,
      on_log=Some(fn(level, message) {
        ignore(level)
        logs.push(message)
      }),
    ),
  ) catch {
    WasmtimeError(message~) =>
      if message.contains("not found") ||
        message.contains("could not be opened") {
        // No runtime or no component on this machine.
        return
      } else {
        abort(message)
      }
  }
  let handle = match opened {
    Some(handle) => handle
    None => return
  }
  defer handle.close()
  handle.enter_initialization(0.0, 1.0)
  handle.exit_initialization()
  handle.set_real(0, 10.0)
  handle.set_real(1, 20.0)
  handle.do_step(0.0, 0.1)
  assert_eq(handle.get_real(2), 30.0)
  assert_true(handle.intermediate_update_count() >= 1)
  let (clock_updates, locks, unlocks) = handle.callback_counts()
  assert_true(clock_updates >= 1)
  assert_true(locks >= 1)
  assert_true(unlocks >= 1)
  let snapshot = handle.save_state()
  handle.set_real(0, 99.0)
  assert_eq(handle.get_real(0), 99.0)
  handle.restore_state(snapshot)
  assert_eq(handle.get_real(0), 10.0)
  handle.set_float32(7, 1.5)
  assert_eq(handle.get_float32(7), 1.5)
  handle.set_int8(3, 12L)
  assert_eq(handle.get_int8(3), 12L)
  handle.set_int16(8, 34L)
  assert_eq(handle.get_int16(8), 34L)
  handle.set_int64(9, 56L)
  assert_eq(handle.get_int64(9), 56L)
  handle.set_uint8(10, 78L)
  assert_eq(handle.get_uint8(10), 78L)
  handle.set_uint16(11, 90L)
  assert_eq(handle.get_uint16(11), 90L)
  handle.set_uint32(12, 123L)
  assert_eq(handle.get_uint32(12), 123L)
  handle.set_uint64(13, 456L)
  assert_eq(handle.get_uint64(13), 456L)
  assert_eq(handle.dependency_count(2), 1UL)
  assert_true(handle.first_dependency(2).contains("dependent"))
  assert_eq(handle.directional_derivative(3.0), 3.0)
  assert_eq(handle.adjoint_derivative(2.0), 2.0)
  handle.set_integer(3, 42)
  assert_eq(handle.get_integer(3), 42)
  handle.set_boolean(4, true)
  assert_true(handle.get_boolean(4))
  handle.set_string(5, "hello")
  assert_eq(handle.get_string(5), "hello")
  handle.set_binary(6, Bytes::from_array([1, 2, 3]))
  assert_eq(handle.get_binary(6).length(), 3)
  handle.enter_event_mode()
  handle.enter_step_mode()
  handle.evaluate_discrete_states()
  let info = handle.update_discrete_states()
  assert_false(info.new_discrete_states_needed)
  handle.set_debug_logging(true)
  handle.enter_configuration()
  handle.exit_configuration()
  handle.set_clock(14, true)
  assert_true(handle.get_clock(14))
  assert_eq(handle.interval_decimal(14), 0.25)
  handle.set_shift_decimal(14, 0.1)
  assert_eq(handle.shift_decimal(14), 0.1)
  handle.set_shift_fraction(14, 3UL, 10UL)
  assert_eq(handle.shift_fraction(14), 3UL)
  handle.set_interval_fraction(14, 1UL, 4UL)
  assert_eq(handle.interval_fraction(14), 1UL)
  handle.set_input_derivative(2, 0, 0.5)
  assert_eq(handle.output_derivative(2, 0), 0.5)
  handle.set_interval_decimal(14, 0.5)
  assert_eq(handle.interval_decimal(14), 0.5)
  handle.reset()
  assert_eq(handle.get_real(0), 0.0)
  handle.terminate()
  assert_true(logs.length() >= 1)
  assert_true(logs[0].contains("instantiated"))
}
