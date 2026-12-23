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
  assert_eq(handle.directional_derivative_values([2, 1], [0], [1.5, 9.0]), [
    1.5, 9.0,
  ])
  assert_eq(handle.adjoint_derivative_values([2], [], [4.0]), [4.0])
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
  handle.set_debug_logging(true, categories=["moonfmi"])
  let rejected = Some(handle.set_debug_logging(true, categories=[""])) catch {
    WasmtimeError(_) => None
  }
  assert_true(rejected is None)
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
  handle.set_shift_decimals([14, 14], [0.1, 0.2])
  assert_eq(handle.shift_decimals([14]), [0.2])
  handle.set_interval_decimals([14], [0.3])
  let intervals = handle.interval_decimals([14])
  assert_eq(intervals.length(), 1)
  assert_eq(intervals[0].0, 0.3)
  assert_true(intervals[0].1 is @fmi.IntervalQualifier::Unchanged)
  handle.set_shift_fractions([14], [(3UL, 10UL)])
  assert_eq(handle.shift_fractions([14]), [(3UL, 10UL)])
  handle.set_interval_fractions([14], [(1UL, 4UL)])
  let fractions = handle.interval_fractions([14])
  assert_eq(fractions.length(), 1)
  assert_eq(fractions[0].0, (1UL, 4UL))
  handle.reset()
  assert_eq(handle.get_real(0), 0.0)
  handle.set_float64_values([40], [1.5, 2.5, 3.5])
  assert_eq(handle.get_float64_values([40], n_values=Some(3)), [1.5, 2.5, 3.5])
  assert_eq(handle.get_float64_values([40], n_values=Some(5)).length(), 3)
  handle.set_float64_values([0, 0], [1.0, 2.0])
  assert_eq(handle.get_float64_values([0]), [2.0])
  handle.set_float32_values([7, 7], [0.25, 0.5])
  assert_eq(handle.get_float32_values([7]), [0.5])
  handle.set_int8_values([3, 3], [1, 2])
  assert_eq(handle.get_int8_values([3]), [2])
  handle.set_int16_values([8, 8], [3, 4])
  assert_eq(handle.get_int16_values([8]), [4])
  handle.set_int32_values([3, 3], [5, 6])
  assert_eq(handle.get_int32_values([3]), [6])
  handle.set_int64_values([9, 9], [7L, 8L])
  assert_eq(handle.get_int64_values([9]), [8L])
  handle.set_uint8_values([10, 10], [9U, 10U])
  assert_eq(handle.get_uint8_values([10]), [10U])
  handle.set_uint16_values([11, 11], [11U, 12U])
  assert_eq(handle.get_uint16_values([11]), [12U])
  handle.set_uint32_values([12, 12], [13U, 14U])
  assert_eq(handle.get_uint32_values([12]), [14U])
  handle.set_uint64_values([13, 13], [15UL, 16UL])
  assert_eq(handle.get_uint64_values([13]), [16UL])
  handle.set_boolean_values([4, 4], [false, true])
  assert_eq(handle.get_boolean_values([4]), [true])
  handle.set_clock_values([14, 14], [true, true])
  assert_eq(handle.get_clock_values([14]), [true])
  handle.set_string_values([5], ["cs-batch"])
  assert_eq(handle.get_string_values([5]), ["cs-batch"])
  handle.set_binary_values([6], [Bytes::from_array([4, 5])])
  assert_eq(handle.get_binary_values([6]).length(), 1)
  handle.terminate()
  assert_true(logs.length() >= 1)
  assert_true(logs[0].contains("instantiated"))
}

///|
/// The adapter must turn one array-valued reference into all its elements;
/// the trait default would read the first element `n_values` times.
test "the CS adapter reads array outputs through the float64 batch" {
  let component = "tests/fmu-wasm/.cache/build/lswasm/lswasm.component.wasm"
  let opened = Some(WasmComponent::open(path=component)) catch {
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
  let instance = WasmCsInstance::new(handle)
  instance.component().set_float64_values([40], [1.5, 2.5, 3.5])
  let values = instance.as_cs().read_real_values(40, 3) catch {
      error => abort(error.message())
    }
  assert_eq(values, [1.5, 2.5, 3.5])
  instance.as_cs().finish()
}
