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
  component.activate(0, 0.2)
  let snapshot = component.save_state()
  assert_eq(snapshot.length(), 4)
  component.reset()
  assert_eq(component.get_real(1), 0.0)
  component.restore_state(snapshot)
  assert_eq(component.get_real(1), 2.0)
  let (dep_count, dep_independent, dep_kind) = component.first_dependency(1)
  assert_eq(dep_count, 1UL)
  assert_eq(dep_independent, 0)
  assert_eq(dep_kind, 0)
  assert_eq(component.dependency_count(2), 0UL)
  assert_eq(component.directional_derivative(1.5), 3.0)
  assert_eq(component.adjoint_derivative(2.0), 4.0)
  assert_eq(component.directional_derivative_values([2, 1], [0], [1.5, 9.0]), [
    3.0, 0.0,
  ])
  assert_eq(component.adjoint_derivative_values([2], [], [4.0]), [8.0])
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
  component.set_float64_values([40], [1.5, 2.5, 3.5])
  assert_eq(component.get_float64_values([40], n_values=Some(3)), [
    1.5, 2.5, 3.5,
  ])
  assert_eq(component.get_float64_values([40], n_values=Some(5)).length(), 3)
  component.set_float64_values([1, 1], [1.25, 2.75])
  assert_eq(component.get_float64_values([1, 1]), [2.75, 2.75])
  component.set_float32_values([1, 1], [0.25, 0.5])
  assert_eq(component.get_float32_values([1]), [0.5])
  component.set_int8_values([1, 1], [-7, -8])
  assert_eq(component.get_int8_values([1]), [-8])
  component.set_int16_values([1, 1], [-3000, -3001])
  assert_eq(component.get_int16_values([1]), [-3001])
  component.set_int32_values([1, 1], [-11, 22])
  assert_eq(component.get_int32_values([1, 1]), [22, 22])
  component.set_int64_values([1, 1], [-5000000000L, 7L])
  assert_eq(component.get_int64_values([1]), [7L])
  component.set_uint8_values([1, 1], [200U, 201U])
  assert_eq(component.get_uint8_values([1]), [201U])
  component.set_uint16_values([1, 1], [60000U, 60001U])
  assert_eq(component.get_uint16_values([1]), [60001U])
  component.set_uint32_values([1, 1], [4000000000U, 4000000001U])
  assert_eq(component.get_uint32_values([1]), [4000000001U])
  component.set_uint64_values([1, 1], [1234567890123UL, 1234567890124UL])
  assert_eq(component.get_uint64_values([1]), [1234567890124UL])
  component.set_boolean_values([1, 1], [false, true])
  assert_eq(component.get_boolean_values([1]), [true])
  component.set_clock_values([0, 0], [true, true])
  assert_eq(component.get_clock_values([0, 0]), [true, true])
  component.set_string_values([1], ["batch"])
  assert_eq(component.get_string_values([1]), ["batch"])
  component.set_binary_values([1], [@utf8.encode("xyz")])
  assert_eq(component.get_binary_values([1]).length(), 1)
  component.set_debug_logging(true, categories=["moonfmi"])
  let rejected = Some(component.set_debug_logging(true, categories=[""])) catch {
    WasmtimeError(_) => None
  }
  assert_true(rejected is None)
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
  assert_eq(shift_value, 50)
  assert_eq(shift_resolution, 1000)
  component.set_interval_decimal(0, 0.2)
  match component.interval(0) {
    Some((interval, _qualifier)) => assert_eq(interval, 0.2)
    None => abort("interval(0) reported NotYetKnown after set-interval-decimal")
  }
  component.set_shift_decimals([0, 0], [0.05, 0.1])
  assert_eq(component.shift_decimals([0]), [0.1])
  component.set_interval_decimals([0], [0.3])
  let intervals = component.interval_decimals([0])
  assert_eq(intervals.length(), 1)
  assert_eq(intervals[0].0, 0.3)
  assert_true(intervals[0].1 is @fmi.IntervalQualifier::Changed)
  component.set_shift_fractions([0], [(1UL, 20UL)])
  assert_eq(component.shift_fractions([0]), [(50UL, 1000UL)])
  component.set_interval_fractions([0], [(1UL, 4UL)])
  let fractions = component.interval_fractions([0])
  assert_eq(fractions.length(), 1)
  assert_eq(fractions[0].0, (250UL, 1000UL))
  assert_true(fractions[0].1 is @fmi.IntervalQualifier::Changed)
  component.terminate()
}
