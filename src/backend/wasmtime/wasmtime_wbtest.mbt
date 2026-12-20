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
  let snapshot = handle.save_state()
  handle.set_real(0, 99.0)
  assert_eq(handle.get_real(0), 99.0)
  handle.restore_state(snapshot)
  assert_eq(handle.get_real(0), 10.0)
  handle.set_integer(3, 42)
  assert_eq(handle.get_integer(3), 42)
  handle.terminate()
  assert_true(logs.length() >= 1)
  assert_true(logs[0].contains("instantiated"))
}
