///|
/// A WebAssembly component FMU driven through the wasmtime C API.
///
/// The shim resolves wasmtime at run time (`MOONFMI_WASMTIME_DLL` or a
/// `wasmtime.dll` on the loader search path), so building this package needs
/// no wasmtime headers or import library.
pub struct WasmComponent {
  handle : @c.Pointer[Unit]
  mut closed : Bool
}

///|
pub suberror WasmtimeError {
  WasmtimeError(message~ : String)
}

///|
#borrow(path, common_name, cs_name, callbacks_name, instantiation_token)
extern "C" fn wasmtime_open(
  path : Bytes,
  common_name : Bytes,
  cs_name : Bytes,
  callbacks_name : Bytes,
  log_sink : (Int32, Bytes) -> Unit,
  log_deliver : FuncRef[((Int32, Bytes) -> Unit, Int32, Bytes) -> Unit],
  instantiation_token : Bytes,
) -> @c.Pointer[Unit] = "moonfmi_wasmtime_open"

///|
extern "C" fn wasmtime_enter_initialization(
  handle : @c.Pointer[Unit],
  start : Double,
  stop : Double,
) -> Int32 = "moonfmi_wasmtime_enter_initialization"

///|
extern "C" fn wasmtime_exit_initialization(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_exit_initialization"

///|
extern "C" fn wasmtime_set_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_set_real"

///|
extern "C" fn wasmtime_get_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_get_real"

///|
extern "C" fn wasmtime_do_step(
  handle : @c.Pointer[Unit],
  current : Double,
  step : Double,
) -> Int32 = "moonfmi_wasmtime_do_step"

///|
extern "C" fn wasmtime_intermediate_updates(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_intermediate_updates"

///|
#borrow(out)
extern "C" fn wasmtime_save_state(
  handle : @c.Pointer[Unit],
  out : Bytes,
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_save_state"

///|
#borrow(data)
extern "C" fn wasmtime_restore_state(
  handle : @c.Pointer[Unit],
  data : Bytes,
  length : Int32,
) -> Int32 = "moonfmi_wasmtime_restore_state"

///|
extern "C" fn wasmtime_set_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_set_int32"

///|
extern "C" fn wasmtime_set_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Float,
) -> Int32 = "moonfmi_wasmtime_set_float32"

///|
extern "C" fn wasmtime_get_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Float = "moonfmi_wasmtime_get_float32"

///|
extern "C" fn wasmtime_get_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_get_int32"

///|
extern "C" fn wasmtime_set_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_set_boolean"

///|
extern "C" fn wasmtime_get_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_get_boolean"

///|
#borrow(text)
extern "C" fn wasmtime_set_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  text : Bytes,
) -> Int32 = "moonfmi_wasmtime_set_string"

///|
extern "C" fn wasmtime_get_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_get_string"

///|
#borrow(data)
extern "C" fn wasmtime_set_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  data : Bytes,
) -> Int32 = "moonfmi_wasmtime_set_binary"

///|
extern "C" fn wasmtime_get_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_get_binary"

///|
extern "C" fn wasmtime_enter_event_mode(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_enter_event_mode"

///|
extern "C" fn wasmtime_enter_step_mode(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_enter_step_mode"

///|
extern "C" fn wasmtime_evaluate_discrete_states(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_evaluate_discrete_states"

///|
extern "C" fn wasmtime_reset(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_reset"

///|
#borrow(categories)
extern "C" fn wasmtime_set_debug_logging(
  handle : @c.Pointer[Unit],
  logging_on : Int32,
  categories : Bytes,
  count : Int32,
) -> Int32 = "moonfmi_wasmtime_set_debug_logging"

///|
extern "C" fn wasmtime_update_discrete_states(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_update_discrete_states"

///|
extern "C" fn wasmtime_terminate(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_terminate"

///|
extern "C" fn wasmtime_close(handle : @c.Pointer[Unit]) -> Unit = "moonfmi_wasmtime_close"

///|
extern "C" fn wasmtime_last_error() -> Bytes = "moonfmi_wasmtime_last_error"

///|
fn wasmtime_error_text() -> String {
  @utf8.decode_lossy(wasmtime_last_error().exact_view())
}

///|
fn wasmtime_check(status : Int32, what : String) -> Unit raise WasmtimeError {
  if status != 0 {
    raise WasmtimeError(message=what + ": " + wasmtime_error_text())
  }
}

///|
/// Opens an LS-WASM co-simulation component and instantiates one instance.
///
/// The interface names default to the LS-WASM package
/// (`fmi:fmi3@3.0.0`); pass explicit names for fixtures that use another
/// package version.
pub fn WasmComponent::open(
  path~ : String,
  common_name~ : String = "fmi:fmi3/common@3.0.0",
  cs_name~ : String = "fmi:fmi3/co-simulation@3.0.0",
  callbacks_name~ : String = "fmi:fmi3/callbacks@3.0.0",
  on_log~ : ((Int32, String) -> Unit)? = None,
  instantiation_token~ : String = "",
) -> WasmComponent raise WasmtimeError {
  let sink : (Int32, Bytes) -> Unit = fn(level, message) {
    match on_log {
      Some(callback) =>
        callback(level, @utf8.decode_lossy(message.exact_view()))
      None => ()
    }
  }
  let handle = wasmtime_open(
    @utf8.encode(path),
    @utf8.encode(common_name),
    @utf8.encode(cs_name),
    @utf8.encode(callbacks_name),
    sink,
    fn(deliver, level, message) { deliver(level, message) },
    @utf8.encode(instantiation_token),
  )
  if handle.is_null() {
    raise WasmtimeError(message=wasmtime_error_text())
  }
  { handle, closed: false, }
}

///|
fn WasmComponent::require_open(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  if self.closed {
    raise WasmtimeError(message="component handle is already closed")
  }
}

///|
pub fn WasmComponent::enter_initialization(
  self : WasmComponent,
  start : Double,
  stop : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_enter_initialization(self.handle, start, stop),
    "enter-initialization-mode",
  )
}

///|
pub fn WasmComponent::exit_initialization(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_exit_initialization(self.handle),
    "exit-initialization-mode",
  )
}

///|
pub fn WasmComponent::set_real(
  self : WasmComponent,
  reference : UInt32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_real(self.handle, reference, value), "set-real")
}

///|
pub fn WasmComponent::get_real(
  self : WasmComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  let value = wasmtime_get_real(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-real: " + message)
  }
  value
}

///|
pub fn WasmComponent::do_step(
  self : WasmComponent,
  current : Double,
  step : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_do_step(self.handle, current, step), "do-step")
}

///|
pub fn WasmComponent::intermediate_update_count(self : WasmComponent) -> Int64 {
  wasmtime_intermediate_updates(self.handle).to_int64()
}

///|
pub fn WasmComponent::save_state(
  self : WasmComponent,
) -> Bytes raise WasmtimeError {
  self.require_open()
  let buffer = Bytes::make(4096, (0).to_byte())
  let length = wasmtime_save_state(self.handle, buffer, buffer.length())
  if length < 0 {
    raise WasmtimeError(message="get-fmu-state: " + wasmtime_error_text())
  }
  Bytes::from_iter(buffer.iter().take(length.to_int()))
}

///|
pub fn WasmComponent::restore_state(
  self : WasmComponent,
  state : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_restore_state(self.handle, state, state.length()),
    "set-fmu-state",
  )
}

///|
pub fn WasmComponent::set_integer(
  self : WasmComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_int32(self.handle, reference, value), "set-int32")
}

///|
pub fn WasmComponent::get_integer(
  self : WasmComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_int32(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int32: " + message)
  }
  value
}

///|
pub fn WasmComponent::set_float32(
  self : WasmComponent,
  reference : UInt32,
  value : Float,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_float32(self.handle, reference, value),
    "set-float32",
  )
}

///|
pub fn WasmComponent::get_float32(
  self : WasmComponent,
  reference : UInt32,
) -> Float raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_float32(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-float32: " + message)
  }
  value
}

///|
pub fn WasmComponent::set_boolean(
  self : WasmComponent,
  reference : UInt32,
  value : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_boolean(self.handle, reference, if value { 1 } else { 0 }),
    "set-boolean",
  )
}

///|
pub fn WasmComponent::get_boolean(
  self : WasmComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_boolean(self.handle, reference)
  let message = wasmtime_error_text()
  if value < 0 || message.length() > 0 {
    raise WasmtimeError(message="get-boolean: " + message)
  }
  value == 1
}

///|
pub fn WasmComponent::set_string(
  self : WasmComponent,
  reference : UInt32,
  value : String,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_string(self.handle, reference, @utf8.encode(value)),
    "set-string",
  )
}

///|
pub fn WasmComponent::get_string(
  self : WasmComponent,
  reference : UInt32,
) -> String raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let bytes = wasmtime_get_string(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-string: " + message)
  }
  @utf8.decode_lossy(bytes.exact_view())
}

///|
pub fn WasmComponent::set_binary(
  self : WasmComponent,
  reference : UInt32,
  value : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_binary(self.handle, reference, value),
    "set-binary",
  )
}

///|
pub fn WasmComponent::get_binary(
  self : WasmComponent,
  reference : UInt32,
) -> Bytes raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let bytes = wasmtime_get_binary(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-binary: " + message)
  }
  bytes
}

///|
pub fn WasmComponent::enter_event_mode(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_enter_event_mode(self.handle), "enter-event-mode")
}

///|
pub fn WasmComponent::enter_step_mode(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_enter_step_mode(self.handle), "enter-step-mode")
}

///|
pub fn WasmComponent::evaluate_discrete_states(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_evaluate_discrete_states(self.handle),
    "evaluate-discrete-states",
  )
}

///|
pub fn WasmComponent::reset(self : WasmComponent) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_reset(self.handle), "reset")
}

///|
pub fn WasmComponent::set_debug_logging(
  self : WasmComponent,
  logging_on : Bool,
  categories~ : Array[String] = [],
) -> Unit raise WasmtimeError {
  self.require_open()
  let packed = wasm_pack_categories(categories)
  wasmtime_check(
    wasmtime_set_debug_logging(
      self.handle,
      if logging_on {
        1
      } else {
        0
      },
      packed,
      categories.length(),
    ),
    "set-debug-logging",
  )
}

///|
pub fn WasmComponent::update_discrete_states(
  self : WasmComponent,
) -> @fmi.EventInfo raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let flags = wasmtime_update_discrete_states(self.handle)
  if flags < 0 {
    raise WasmtimeError(
      message="update-discrete-states: " + wasmtime_error_text(),
    )
  }
  {
    new_discrete_states_needed: (flags & 1) != 0,
    terminate_simulation: (flags & 2) != 0,
    nominals_changed: (flags & 4) != 0,
    states_changed: (flags & 8) != 0,
    next_event_time_defined: (flags & 16) != 0,
    next_event_time: 0.0,
  }
}

///|
pub fn WasmComponent::terminate(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_terminate(self.handle), "terminate")
}

///|
pub fn WasmComponent::close(self : WasmComponent) -> Unit {
  if !self.closed {
    wasmtime_close(self.handle)
    self.closed = true
  }
}

///|
extern "C" fn wasmtime_set_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_int8"

///|
extern "C" fn wasmtime_get_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_int8"

///|
pub fn WasmComponent::set_int8(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_int8(self.handle, reference, value), "set-int8")
}

///|
pub fn WasmComponent::get_int8(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_int8(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int8: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_int16"

///|
extern "C" fn wasmtime_get_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_int16"

///|
pub fn WasmComponent::set_int16(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_int16(self.handle, reference, value), "set-int16")
}

///|
pub fn WasmComponent::get_int16(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_int16(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int16: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_int64"

///|
extern "C" fn wasmtime_get_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_int64"

///|
pub fn WasmComponent::set_int64(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_int64(self.handle, reference, value), "set-int64")
}

///|
pub fn WasmComponent::get_int64(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_int64(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int64: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_uint8"

///|
extern "C" fn wasmtime_get_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_uint8"

///|
pub fn WasmComponent::set_uint8(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(wasmtime_set_uint8(self.handle, reference, value), "set-uint8")
}

///|
pub fn WasmComponent::get_uint8(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_uint8(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint8: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_uint16"

///|
extern "C" fn wasmtime_get_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_uint16"

///|
pub fn WasmComponent::set_uint16(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_uint16(self.handle, reference, value),
    "set-uint16",
  )
}

///|
pub fn WasmComponent::get_uint16(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_uint16(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint16: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_uint32"

///|
extern "C" fn wasmtime_get_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_uint32"

///|
pub fn WasmComponent::set_uint32(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_uint32(self.handle, reference, value),
    "set-uint32",
  )
}

///|
pub fn WasmComponent::get_uint32(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_uint32(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint32: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_set_uint64"

///|
extern "C" fn wasmtime_get_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_get_uint64"

///|
pub fn WasmComponent::set_uint64(
  self : WasmComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_uint64(self.handle, reference, value),
    "set-uint64",
  )
}

///|
pub fn WasmComponent::get_uint64(
  self : WasmComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_uint64(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint64: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_dependency_count(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_dependency_count"

///|
extern "C" fn wasmtime_directional_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_directional_derivative"

///|
extern "C" fn wasmtime_adjoint_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_adjoint_derivative"

///|
pub fn WasmComponent::dependency_count(
  self : WasmComponent,
  reference : UInt32,
) -> UInt64 {
  wasmtime_dependency_count(self.handle, reference)
}

///|
pub fn WasmComponent::directional_derivative(
  self : WasmComponent,
  seed : Double,
) -> Double {
  wasmtime_directional_derivative(self.handle, seed)
}

///|
pub fn WasmComponent::adjoint_derivative(
  self : WasmComponent,
  seed : Double,
) -> Double {
  wasmtime_adjoint_derivative(self.handle, seed)
}

///|
extern "C" fn wasmtime_first_dependency(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_first_dependency"

///|
pub fn WasmComponent::first_dependency(
  self : WasmComponent,
  reference : UInt32,
) -> String {
  @utf8.decode_lossy(
    wasmtime_first_dependency(self.handle, reference).exact_view(),
  )
}

///|
extern "C" fn wasmtime_cs_clock_updates(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_cs_clock_updates"

///|
extern "C" fn wasmtime_cs_lock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_cs_lock_count"

///|
extern "C" fn wasmtime_cs_unlock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_cs_unlock_count"

///|
pub fn WasmComponent::callback_counts(
  self : WasmComponent,
) -> (Int32, Int32, Int32) {
  (
    wasmtime_cs_clock_updates(self.handle),
    wasmtime_cs_lock_count(self.handle),
    wasmtime_cs_unlock_count(self.handle),
  )
}

///|
extern "C" fn wasmtime_enter_configuration(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_enter_configuration"

///|
extern "C" fn wasmtime_exit_configuration(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_exit_configuration"

///|
extern "C" fn wasmtime_set_clock(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  active : Int32,
) -> Int32 = "moonfmi_wasmtime_set_clock"

///|
extern "C" fn wasmtime_get_clock(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_get_clock"

///|
pub fn WasmComponent::enter_configuration(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_enter_configuration(self.handle),
    "enter-configuration-mode",
  )
}

///|
pub fn WasmComponent::exit_configuration(
  self : WasmComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_exit_configuration(self.handle),
    "exit-configuration-mode",
  )
}

///|
pub fn WasmComponent::set_clock(
  self : WasmComponent,
  reference : UInt32,
  active : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_clock(self.handle, reference, if active { 1 } else { 0 }),
    "set-clock",
  )
}

///|
pub fn WasmComponent::get_clock(
  self : WasmComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_get_clock(self.handle, reference)
  let message = wasmtime_error_text()
  if value < 0 || message.length() > 0 {
    raise WasmtimeError(message="get-clock: " + message)
  }
  value == 1
}

///|
extern "C" fn wasmtime_set_interval_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  interval : Double,
) -> Int32 = "moonfmi_wasmtime_set_interval_decimal"

///|
extern "C" fn wasmtime_interval_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_interval_decimal"

///|
pub fn WasmComponent::set_interval_decimal(
  self : WasmComponent,
  reference : UInt32,
  interval : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_interval_decimal(self.handle, reference, interval),
    "set-interval-decimal",
  )
}

///|
pub fn WasmComponent::interval_decimal(
  self : WasmComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_interval_decimal(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-interval-decimal: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_set_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  shift : Double,
) -> Int32 = "moonfmi_wasmtime_set_shift_decimal"

///|
extern "C" fn wasmtime_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_shift_decimal"

///|
pub fn WasmComponent::set_shift_decimal(
  self : WasmComponent,
  reference : UInt32,
  shift : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_shift_decimal(self.handle, reference, shift),
    "set-shift-decimal",
  )
}

///|
pub fn WasmComponent::shift_decimal(
  self : WasmComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_shift_decimal(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-shift-decimal: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_shift_fraction"

///|
pub fn WasmComponent::shift_fraction(
  self : WasmComponent,
  reference : UInt32,
) -> UInt64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let counter = wasmtime_shift_fraction(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-shift-fraction: " + message)
  }
  counter
}

///|
extern "C" fn wasmtime_set_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Int32 = "moonfmi_wasmtime_set_shift_fraction"

///|
pub fn WasmComponent::set_shift_fraction(
  self : WasmComponent,
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_shift_fraction(self.handle, reference, counter, resolution),
    "set-shift-fraction",
  )
}

///|
extern "C" fn wasmtime_set_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Int32 = "moonfmi_wasmtime_set_interval_fraction"

///|
extern "C" fn wasmtime_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_interval_fraction"

///|
extern "C" fn wasmtime_set_input_derivative(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  order : UInt32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_set_input_derivative"

///|
extern "C" fn wasmtime_output_derivative(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  order : UInt32,
) -> Double = "moonfmi_wasmtime_output_derivative"

///|
pub fn WasmComponent::set_interval_fraction(
  self : WasmComponent,
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_interval_fraction(self.handle, reference, counter, resolution),
    "set-interval-fraction",
  )
}

///|
pub fn WasmComponent::interval_fraction(
  self : WasmComponent,
  reference : UInt32,
) -> UInt64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let counter = wasmtime_interval_fraction(self.handle, reference)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-interval-fraction: " + message)
  }
  counter
}

///|
pub fn WasmComponent::set_input_derivative(
  self : WasmComponent,
  reference : UInt32,
  order : UInt32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  wasmtime_check(
    wasmtime_set_input_derivative(self.handle, reference, order, value),
    "set-input-derivatives",
  )
}

///|
pub fn WasmComponent::output_derivative(
  self : WasmComponent,
  reference : UInt32,
  order : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_output_derivative(self.handle, reference, order)
  let message = wasmtime_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-output-derivatives: " + message)
  }
  value
}

// List-shaped channels. The WIT takes `list<value-reference>` plus `list<T>`
// and returns `list<T>`; one reference may cover several values (array
// variables), so `n_values` defaults to the reference count.

///|
#borrow(references, values)
extern "C" fn wasmtime_set_float64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_float64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_float64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_float64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_float32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_float32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_float32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_float32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_int8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_int8_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_int8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_int8_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_int16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_int16_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_int16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_int16_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_int32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_int32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_int32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_int32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_int64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_int64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_int64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_int64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_uint8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_uint8_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_uint8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_uint8_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_uint16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_uint16_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_uint16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_uint16_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_uint32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_uint32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_uint32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_uint32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_uint64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_uint64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_uint64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_uint64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_boolean_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_boolean_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_boolean_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_boolean_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_clock_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_clock_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_clock_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_clock_values"

///|
pub fn WasmComponent::set_float64_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-float64: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_float64_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-float64",
  )
}

///|
pub fn WasmComponent::get_float64_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-float64")
  let out : FixedArray[Double] = FixedArray::make(capacity, 0.0)
  wasmtime_clear_error()
  let count = wasmtime_get_float64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-float64: " + wasmtime_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmComponent::set_float32_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-float32: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_float32_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-float32",
  )
}

///|
pub fn WasmComponent::get_float32_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-float32")
  let out : FixedArray[Double] = FixedArray::make(capacity, 0.0)
  wasmtime_clear_error()
  let count = wasmtime_get_float32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-float32: " + wasmtime_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmComponent::set_int8_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int8: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_int8_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-int8",
  )
}

///|
pub fn WasmComponent::get_int8_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int8")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_get_int8_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int8: " + wasmtime_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmComponent::set_int16_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int16: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_int16_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-int16",
  )
}

///|
pub fn WasmComponent::get_int16_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int16")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_get_int16_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int16: " + wasmtime_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmComponent::set_int32_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int32: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_int32_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-int32",
  )
}

///|
pub fn WasmComponent::get_int32_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int32")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_get_int32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int32: " + wasmtime_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmComponent::set_int64_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Int64],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int64: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_int64_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-int64",
  )
}

///|
pub fn WasmComponent::get_int64_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int64] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int64")
  let out : FixedArray[Int64] = FixedArray::make(capacity, 0L)
  wasmtime_clear_error()
  let count = wasmtime_get_int64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int64: " + wasmtime_error_text())
  }
  wasm_batch_out_int64(out, count)
}

///|
pub fn WasmComponent::set_uint8_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint8: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_uint8_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-uint8",
  )
}

///|
pub fn WasmComponent::get_uint8_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint8")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_get_uint8_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint8: " + wasmtime_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmComponent::set_uint16_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint16: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_uint16_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-uint16",
  )
}

///|
pub fn WasmComponent::get_uint16_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint16")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_get_uint16_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint16: " + wasmtime_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmComponent::set_uint32_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint32: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_uint32_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-uint32",
  )
}

///|
pub fn WasmComponent::get_uint32_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint32")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_get_uint32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint32: " + wasmtime_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmComponent::set_uint64_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[UInt64],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint64: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_uint64_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ),
    "set-uint64",
  )
}

///|
pub fn WasmComponent::get_uint64_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt64] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint64")
  let out : FixedArray[UInt64] = FixedArray::make(capacity, 0UL)
  wasmtime_clear_error()
  let count = wasmtime_get_uint64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint64: " + wasmtime_error_text())
  }
  wasm_batch_out_uint64(out, count)
}

///|
pub fn WasmComponent::set_boolean_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Bool],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let flags = wasm_batch_flags(values)
  if refs.length() == 0 || flags.length() == 0 {
    raise WasmtimeError(message="set-boolean: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_boolean_values(
      self.handle,
      refs,
      refs.length(),
      flags,
      flags.length(),
    ),
    "set-boolean",
  )
}

///|
pub fn WasmComponent::get_boolean_values(
  self : WasmComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Bool] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-boolean")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_get_boolean_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-boolean: " + wasmtime_error_text())
  }
  wasm_batch_out_booleans(out, count)
}

///|
pub fn WasmComponent::set_clock_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Bool],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let flags = wasm_batch_flags(values)
  if refs.length() == 0 || flags.length() == 0 {
    raise WasmtimeError(message="set-clock: empty references or values")
  }
  wasmtime_check(
    wasmtime_set_clock_values(
      self.handle,
      refs,
      refs.length(),
      flags,
      flags.length(),
    ),
    "set-clock",
  )
}

///|
pub fn WasmComponent::get_clock_values(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[Bool] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-clock: empty references")
  }
  let out : FixedArray[Int32] = FixedArray::make(refs.length(), 0)
  wasmtime_clear_error()
  let count = wasmtime_get_clock_values(
    self.handle,
    refs,
    refs.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-clock: " + wasmtime_error_text())
  }
  wasm_batch_out_booleans(out, count)
}

///|
/// `list<string>` is one string per reference (no array variables), so the
/// batch form is a single call per reference.
pub fn WasmComponent::set_string_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[String],
) -> Unit raise WasmtimeError {
  self.require_open()
  if references.length() != values.length() {
    raise WasmtimeError(
      message="set-string: references and values differ in length",
    )
  }
  for index, reference in references {
    self.set_string(reference, values[index])
  }
}

///|
pub fn WasmComponent::get_string_values(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[String] raise WasmtimeError {
  self.require_open()
  let result : Array[String] = []
  for reference in references {
    result.push(self.get_string(reference))
  }
  result
}

///|
pub fn WasmComponent::set_binary_values(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Bytes],
) -> Unit raise WasmtimeError {
  self.require_open()
  if references.length() != values.length() {
    raise WasmtimeError(
      message="set-binary: references and values differ in length",
    )
  }
  for index, reference in references {
    self.set_binary(reference, values[index])
  }
}

///|
pub fn WasmComponent::get_binary_values(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[Bytes] raise WasmtimeError {
  self.require_open()
  let result : Array[Bytes] = []
  for reference in references {
    result.push(self.get_binary(reference))
  }
  result
}

///|
#borrow(unknowns, knowns, seed, out)
extern "C" fn wasmtime_directional_derivative_values(
  handle : @c.Pointer[Unit],
  unknowns : FixedArray[UInt32],
  n_unknowns : Int32,
  knowns : FixedArray[UInt32],
  n_knowns : Int32,
  seed : FixedArray[Double],
  n_seed : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_directional_derivative_values"

///|
#borrow(unknowns, knowns, seed, out)
extern "C" fn wasmtime_adjoint_derivative_values(
  handle : @c.Pointer[Unit],
  unknowns : FixedArray[UInt32],
  n_unknowns : Int32,
  knowns : FixedArray[UInt32],
  n_knowns : Int32,
  seed : FixedArray[Double],
  n_seed : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_adjoint_derivative_values"

///|
pub fn WasmComponent::directional_derivative_values(
  self : WasmComponent,
  unknowns : Array[UInt32],
  knowns : Array[UInt32],
  seed : Array[Double],
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let unknown_refs = FixedArray::from_array(unknowns)
  let known_refs = FixedArray::from_array(knowns)
  let seeds = FixedArray::from_array(seed)
  if unknown_refs.length() == 0 || seeds.length() == 0 {
    raise WasmtimeError(
      message="directional-derivative: empty unknowns or seed",
    )
  }
  let out : FixedArray[Double] = FixedArray::make(unknown_refs.length(), 0.0)
  wasmtime_clear_error()
  let count = wasmtime_directional_derivative_values(
    self.handle,
    unknown_refs,
    unknown_refs.length(),
    known_refs,
    known_refs.length(),
    seeds,
    seeds.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(
      message="directional-derivative: " + wasmtime_error_text(),
    )
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmComponent::adjoint_derivative_values(
  self : WasmComponent,
  unknowns : Array[UInt32],
  knowns : Array[UInt32],
  seed : Array[Double],
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let unknown_refs = FixedArray::from_array(unknowns)
  let known_refs = FixedArray::from_array(knowns)
  let seeds = FixedArray::from_array(seed)
  if unknown_refs.length() == 0 || seeds.length() == 0 {
    raise WasmtimeError(message="adjoint-derivative: empty unknowns or seed")
  }
  let out : FixedArray[Double] = FixedArray::make(unknown_refs.length(), 0.0)
  wasmtime_clear_error()
  let count = wasmtime_adjoint_derivative_values(
    self.handle,
    unknown_refs,
    unknown_refs.length(),
    known_refs,
    known_refs.length(),
    seeds,
    seeds.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="adjoint-derivative: " + wasmtime_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
#borrow(references, values)
extern "C" fn wasmtime_set_shift_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_shift_decimal_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_get_shift_decimal_values_read(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_shift_decimal_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_set_interval_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_interval_decimal_values"

///|
#borrow(references, out, qualifiers)
extern "C" fn wasmtime_get_interval_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  qualifiers : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_interval_decimal_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_set_shift_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_shift_fraction_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_get_shift_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_shift_fraction_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_set_interval_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_set_interval_fraction_values"

///|
#borrow(references, counters, resolutions, qualifiers)
extern "C" fn wasmtime_get_interval_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  qualifiers : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_get_interval_fraction_values"

///|
pub fn WasmComponent::set_shift_decimals(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-shift-decimal: empty references or values")
  }
  if wasmtime_set_shift_decimal_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-shift-decimal: " + wasmtime_error_text())
  }
}

///|
pub fn WasmComponent::shift_decimals(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-shift-decimal: empty references")
  }
  let out : FixedArray[Double] = FixedArray::make(refs.length(), 0.0)
  wasmtime_clear_error()
  let count = wasmtime_get_shift_decimal_values_read(
    self.handle,
    refs,
    refs.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-shift-decimal: " + wasmtime_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmComponent::set_interval_decimals(
  self : WasmComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(
      message="set-interval-decimal: empty references or values",
    )
  }
  if wasmtime_set_interval_decimal_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ) !=
    0 {
    raise WasmtimeError(
      message="set-interval-decimal: " + wasmtime_error_text(),
    )
  }
}

///|
pub fn WasmComponent::interval_decimals(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[(Double, @fmi.IntervalQualifier)] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-interval-decimal: empty references")
  }
  let out : FixedArray[Double] = FixedArray::make(refs.length(), 0.0)
  let qualifiers : FixedArray[Int32] = FixedArray::make(refs.length(), 0)
  wasmtime_clear_error()
  let count = wasmtime_get_interval_decimal_values(
    self.handle,
    refs,
    refs.length(),
    out,
    qualifiers,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(
      message="get-interval-decimal: " + wasmtime_error_text(),
    )
  }
  let result : Array[(Double, @fmi.IntervalQualifier)] = []
  for index = 0; index < count; index = index + 1 {
    result.push((out[index], wasm_interval_qualifier(qualifiers[index])))
  }
  result
}

///|
pub fn WasmComponent::set_shift_fractions(
  self : WasmComponent,
  references : Array[UInt32],
  fractions : Array[(UInt64, UInt64)],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let counters : FixedArray[UInt64] = FixedArray::make(fractions.length(), 0UL)
  let resolutions : FixedArray[UInt64] = FixedArray::make(
    fractions.length(),
    1UL,
  )
  for index, fraction in fractions {
    counters[index] = fraction.0
    resolutions[index] = fraction.1
  }
  if refs.length() == 0 || fractions.length() == 0 {
    raise WasmtimeError(
      message="set-shift-fraction: empty references or values",
    )
  }
  if wasmtime_set_shift_fraction_values(
      self.handle,
      refs,
      refs.length(),
      counters,
      resolutions,
      fractions.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-shift-fraction: " + wasmtime_error_text())
  }
}

///|
pub fn WasmComponent::shift_fractions(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[(UInt64, UInt64)] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-shift-fraction: empty references")
  }
  let counters : FixedArray[UInt64] = FixedArray::make(refs.length(), 0UL)
  let resolutions : FixedArray[UInt64] = FixedArray::make(refs.length(), 1UL)
  wasmtime_clear_error()
  let count = wasmtime_get_shift_fraction_values(
    self.handle,
    refs,
    refs.length(),
    counters,
    resolutions,
    refs.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-shift-fraction: " + wasmtime_error_text())
  }
  let result : Array[(UInt64, UInt64)] = []
  for index = 0; index < count; index = index + 1 {
    result.push((counters[index], resolutions[index]))
  }
  result
}

///|
pub fn WasmComponent::set_interval_fractions(
  self : WasmComponent,
  references : Array[UInt32],
  fractions : Array[(UInt64, UInt64)],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let counters : FixedArray[UInt64] = FixedArray::make(fractions.length(), 0UL)
  let resolutions : FixedArray[UInt64] = FixedArray::make(
    fractions.length(),
    1UL,
  )
  for index, fraction in fractions {
    counters[index] = fraction.0
    resolutions[index] = fraction.1
  }
  if refs.length() == 0 || fractions.length() == 0 {
    raise WasmtimeError(
      message="set-interval-fraction: empty references or values",
    )
  }
  if wasmtime_set_interval_fraction_values(
      self.handle,
      refs,
      refs.length(),
      counters,
      resolutions,
      fractions.length(),
    ) !=
    0 {
    raise WasmtimeError(
      message="set-interval-fraction: " + wasmtime_error_text(),
    )
  }
}

///|
pub fn WasmComponent::interval_fractions(
  self : WasmComponent,
  references : Array[UInt32],
) -> Array[((UInt64, UInt64), @fmi.IntervalQualifier)] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-interval-fraction: empty references")
  }
  let counters : FixedArray[UInt64] = FixedArray::make(refs.length(), 0UL)
  let resolutions : FixedArray[UInt64] = FixedArray::make(refs.length(), 1UL)
  let qualifiers : FixedArray[Int32] = FixedArray::make(refs.length(), 0)
  wasmtime_clear_error()
  let count = wasmtime_get_interval_fraction_values(
    self.handle,
    refs,
    refs.length(),
    counters,
    resolutions,
    qualifiers,
    refs.length(),
  )
  if count < 0 {
    raise WasmtimeError(
      message="get-interval-fraction: " + wasmtime_error_text(),
    )
  }
  let result : Array[((UInt64, UInt64), @fmi.IntervalQualifier)] = []
  for index = 0; index < count; index = index + 1 {
    result.push(
      (
        (counters[index], resolutions[index]),
        wasm_interval_qualifier(qualifiers[index]),
      ),
    )
  }
  result
}
