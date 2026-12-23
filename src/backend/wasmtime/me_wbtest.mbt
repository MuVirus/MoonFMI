///|
/// Drives the LS-WASM Dahlquist ME component produced by
/// `node tests/fmu-wasm/run.mjs build-lswasm-me`.
///
/// Skips silently when the component or the wasmtime runtime is missing.
test "wasmtime drives the LS-WASM Dahlquist ME component" {
  let component = "tests/fmu-wasm/.cache/build/lswasm-me/lswasm-me.component.wasm"
  let logs : Array[String] = []
  let opened = Some(
    WasmMeComponent::open(
      path=component,
      state_count=1,
      indicator_count=0,
      on_log=Some(fn(level, message) {
        ignore(level)
        logs.push(message)
      }),
    ),
  ) catch {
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
  component.enter_continuous_time_mode()
  component.set_time(0.0)
  assert_eq(component.get_state(0), 1.0)
  assert_eq(component.get_derivative(0), -1.0)
  let (enter_event, terminate) = component.completed_step(true)
  assert_false(enter_event)
  assert_false(terminate)
  let (clock_updates, locks, unlocks) = component.callback_counts()
  assert_true(clock_updates >= 1)
  assert_true(locks >= 1)
  assert_true(unlocks >= 1)
  component.set_debug_logging(true, categories=["moonfmi"])
  let rejected = Some(component.set_debug_logging(true, categories=[""])) catch {
    WasmtimeError(_) => None
  }
  assert_true(rejected is None)
  component.enter_configuration()
  component.exit_configuration()
  component.enter_step_mode()
  component.evaluate_discrete_states()
  component.reset()
  component.set_boolean(21, true)
  assert_true(component.get_boolean(21))
  component.set_string(22, "me")
  assert_eq(component.get_string(22), "me")
  component.set_binary(23, Bytes::from_array([1, 2]))
  assert_eq(component.get_binary(23).length(), 2)
  component.set_uint16(28, 90U)
  assert_eq(component.get_uint16(28), 90U)
  assert_eq(component.dependency_count(2), 1UL)
  assert_true(component.first_dependency(2).contains("dependent"))
  assert_eq(component.directional_derivative(2.5), 2.5)
  assert_eq(component.adjoint_derivative(1.5), 1.5)
  assert_eq(component.directional_derivative_values([2, 1], [0], [1.5, 9.0]), [
    1.5, 9.0,
  ])
  assert_eq(component.adjoint_derivative_values([2], [], [4.0]), [4.0])
  assert_eq(component.state_count(), 1UL)
  assert_eq(component.indicator_count(), 0UL)
  assert_eq(component.output_derivative(2, 0), 0.5)
  assert_eq(component.interval_decimal(31), 0.25)
  component.set_interval_decimal(31, 0.5)
  assert_eq(component.interval_decimal(31), 0.5)
  component.set_shift_fraction(31, 3UL, 10UL)
  let (sc, _sr) = component.shift_fraction(31)
  assert_eq(sc, 3UL)
  component.set_interval_fraction(31, 1UL, 4UL)
  assert_eq(component.interval_fraction(31), 1UL)
  component.set_shift_decimal(31, 0.1)
  assert_eq(component.shift_decimal(31), 0.1)
  let snapshot = component.save_state()
  component.set_time(0.5)
  component.restore_state(snapshot)
  assert_true(snapshot.length() > 0)
  component.set_shift_decimals([31, 31], [0.1, 0.2])
  assert_eq(component.shift_decimals([31]), [0.2])
  component.set_interval_decimals([31], [0.3])
  let intervals = component.interval_decimals([31])
  assert_eq(intervals.length(), 1)
  assert_eq(intervals[0].0, 0.3)
  assert_true(intervals[0].1 is @fmi.IntervalQualifier::Unchanged)
  component.set_shift_fractions([31], [(3UL, 10UL)])
  assert_eq(component.shift_fractions([31]), [(3UL, 10UL)])
  component.set_interval_fractions([31], [(1UL, 4UL)])
  let fractions = component.interval_fractions([31])
  assert_eq(fractions.length(), 1)
  assert_eq(fractions[0].0, (1UL, 4UL))
  component.set_uint32(29, 123U)
  assert_eq(component.get_uint32(29), 123U)
  component.set_uint64(30, 456UL)
  assert_eq(component.get_uint64(30), 456UL)
  component.set_float32(31, 1.5)
  assert_eq(component.get_float32(31), 1.5)
  component.set_uint8(27, 78U)
  assert_eq(component.get_uint8(27), 78U)
  component.set_int64(26, 56L)
  assert_eq(component.get_int64(26), 56L)
  component.set_int16(25, 34)
  assert_eq(component.get_int16(25), 34)
  component.set_int8(24, 12)
  assert_eq(component.get_int8(24), 12)
  component.set_integer32(20, 7)
  assert_eq(component.get_integer32(20), 7)
  component.set_float64_values([0, 0], [0.25, 0.5])
  assert_eq(component.get_float64_values([0]), [0.5])
  component.set_float64_values([40], [1.5, 2.5, 3.5])
  assert_eq(component.get_float64_values([40], n_values=Some(3)), [
    1.5, 2.5, 3.5,
  ])
  assert_eq(component.get_float64_values([40], n_values=Some(5)).length(), 3)
  component.set_float32_values([31, 31], [0.25, 0.5])
  assert_eq(component.get_float32_values([31]), [0.5])
  component.set_int8_values([24, 24], [1, 2])
  assert_eq(component.get_int8_values([24]), [2])
  component.set_int16_values([25, 25], [3, 4])
  assert_eq(component.get_int16_values([25]), [4])
  component.set_int32_values([20, 20], [5, 6])
  assert_eq(component.get_int32_values([20]), [6])
  component.set_int64_values([26, 26], [7L, 8L])
  assert_eq(component.get_int64_values([26]), [8L])
  component.set_uint8_values([27, 27], [9U, 10U])
  assert_eq(component.get_uint8_values([27]), [10U])
  component.set_uint16_values([28, 28], [11U, 12U])
  assert_eq(component.get_uint16_values([28]), [12U])
  component.set_uint32_values([29, 29], [13U, 14U])
  assert_eq(component.get_uint32_values([29]), [14U])
  component.set_uint64_values([30, 30], [15UL, 16UL])
  assert_eq(component.get_uint64_values([30]), [16UL])
  component.set_boolean_values([21, 21], [false, true])
  assert_eq(component.get_boolean_values([21]), [true])
  component.set_clock_values([32, 32], [true, true])
  assert_eq(component.get_clock_values([32]), [true])
  assert_true(component.get_clock(32))
  component.set_clock(32, false)
  assert_false(component.get_clock(32))
  component.set_string_values([22], ["me-batch"])
  assert_eq(component.get_string_values([22]), ["me-batch"])
  component.set_binary_values([23], [Bytes::from_array([3, 4])])
  assert_eq(component.get_binary_values([23]).length(), 1)
  component.terminate()
}

///|
/// The adapter must turn one array-valued reference into all its elements;
/// the trait default would read the first element `n_values` times.
test "the ME adapter reads array outputs through the float64 batch" {
  let component = "tests/fmu-wasm/.cache/build/lswasm-me/lswasm-me.component.wasm"
  let opened = Some(
    WasmMeComponent::open(path=component, state_count=1, indicator_count=0),
  ) catch {
    WasmtimeError(message~) =>
      if message.contains("not found") ||
        message.contains("could not be opened") {
        return
      } else {
        abort(message)
      }
  }
  let handle = match opened {
    Some(handle) => handle
    None => return
  }
  let instance = WasmMeInstance::new(handle)
  instance.component().set_float64_values([40], [1.5, 2.5, 3.5])
  let values = instance.as_me().read_real_values(40, 3) catch {
      error => abort(error.message())
    }
  assert_eq(values, [1.5, 2.5, 3.5])
  instance.as_me().finish()
}
