///|
/// Model-exchange driver over the wasmtime C API (LS-WASM
/// `fmi:fmi3/model-exchange`).
pub struct WasmMeComponent {
  handle : @c.Pointer[Unit]
  state_count : Int32
  indicator_count : Int32
  mut closed : Bool
}

///|
#borrow(path, common_name, me_name, callbacks_name, instantiation_token)
extern "C" fn wasmtime_open_me(
  path : Bytes,
  common_name : Bytes,
  me_name : Bytes,
  callbacks_name : Bytes,
  log_sink : (Int32, Bytes) -> Unit,
  log_deliver : FuncRef[((Int32, Bytes) -> Unit, Int32, Bytes) -> Unit],
  instantiation_token : Bytes,
) -> @c.Pointer[Unit] = "moonfmi_wasmtime_open_me"

///|
extern "C" fn wasmtime_me_initialize(
  handle : @c.Pointer[Unit],
  start : Double,
  stop : Double,
) -> Int32 = "moonfmi_wasmtime_me_initialize"

///|
extern "C" fn wasmtime_me_set_time(
  handle : @c.Pointer[Unit],
  time : Double,
) -> Int32 = "moonfmi_wasmtime_me_set_time"

///|
extern "C" fn wasmtime_me_set_state(
  handle : @c.Pointer[Unit],
  index : Int32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_me_set_state"

///|
extern "C" fn wasmtime_me_get_state(
  handle : @c.Pointer[Unit],
  index : Int32,
) -> Double = "moonfmi_wasmtime_me_get_state"

///|
extern "C" fn wasmtime_me_get_derivative(
  handle : @c.Pointer[Unit],
  index : Int32,
) -> Double = "moonfmi_wasmtime_me_get_derivative"

///|
extern "C" fn wasmtime_me_get_indicator(
  handle : @c.Pointer[Unit],
  index : Int32,
) -> Double = "moonfmi_wasmtime_me_get_indicator"

///|
extern "C" fn wasmtime_me_get_nominal(
  handle : @c.Pointer[Unit],
  index : Int32,
) -> Double = "moonfmi_wasmtime_me_get_nominal"

///|
extern "C" fn wasmtime_me_enter_event(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_enter_event_mode"

///|
extern "C" fn wasmtime_me_enter_continuous(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_enter_continuous"

///|
extern "C" fn wasmtime_me_completed_step(
  handle : @c.Pointer[Unit],
  no_state : Int32,
) -> Int32 = "moonfmi_wasmtime_me_completed_step"

///|
extern "C" fn wasmtime_me_update_discrete(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_update_discrete"

///|
extern "C" fn wasmtime_me_next_event_time(handle : @c.Pointer[Unit]) -> Double = "moonfmi_wasmtime_me_next_event_time"

///|
extern "C" fn wasmtime_me_set_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_me_set_real"

///|
extern "C" fn wasmtime_me_get_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_me_get_real"

///|
extern "C" fn wasmtime_me_terminate(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_terminate"

///|
extern "C" fn wasmtime_me_close(handle : @c.Pointer[Unit]) -> Unit = "moonfmi_wasmtime_me_close"

///|
extern "C" fn wasmtime_clear_error() -> Unit = "moonfmi_wasmtime_clear_error"

///|
fn me_error_text() -> String {
  @utf8.decode_lossy(wasmtime_last_error().exact_view())
}

///|
fn me_check(status : Int32, what : String) -> Unit raise WasmtimeError {
  if status != 0 {
    raise WasmtimeError(message=what + ": " + me_error_text())
  }
}

///|
pub fn WasmMeComponent::open(
  path~ : String,
  common_name~ : String = "fmi:fmi3/common@3.0.0",
  me_name~ : String = "fmi:fmi3/model-exchange@3.0.0",
  callbacks_name~ : String = "fmi:fmi3/callbacks@3.0.0",
  state_count~ : Int32,
  indicator_count~ : Int32 = 0,
  on_log~ : ((Int32, String) -> Unit)? = None,
  instantiation_token~ : String = "",
) -> WasmMeComponent raise WasmtimeError {
  let sink : (Int32, Bytes) -> Unit = fn(level, message) {
    match on_log {
      Some(callback) =>
        callback(level, @utf8.decode_lossy(message.exact_view()))
      None => ()
    }
  }
  let handle = wasmtime_open_me(
    @utf8.encode(path),
    @utf8.encode(common_name),
    @utf8.encode(me_name),
    @utf8.encode(callbacks_name),
    sink,
    fn(deliver, level, message) { deliver(level, message) },
    @utf8.encode(instantiation_token),
  )
  if handle.is_null() {
    raise WasmtimeError(message=me_error_text())
  }
  { handle, state_count, indicator_count, closed: false, }
}

///|
fn WasmMeComponent::require_open(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  if self.closed {
    raise WasmtimeError(message="component handle is already closed")
  }
}

///|
pub fn WasmMeComponent::initialize(
  self : WasmMeComponent,
  start : Double,
  stop : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_initialize(self.handle, start, stop), "initialize")
}

///|
pub fn WasmMeComponent::set_time(
  self : WasmMeComponent,
  time : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_time(self.handle, time), "set-time")
}

///|
pub fn WasmMeComponent::enter_continuous_time_mode(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_enter_continuous(self.handle),
    "enter-continuous-time-mode",
  )
}

///|
pub fn WasmMeComponent::enter_event_mode(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_enter_event(self.handle), "enter-event-mode")
}

///|
pub fn WasmMeComponent::set_state(
  self : WasmMeComponent,
  index : Int32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_state(self.handle, index, value), "set-state")
}

///|
fn WasmMeComponent::read_value(
  _self : WasmMeComponent,
  value : Double,
  what : String,
) -> Double raise WasmtimeError {
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message=what + ": " + message)
  }
  value
}

///|
pub fn WasmMeComponent::get_state(
  self : WasmMeComponent,
  index : Int32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  self.read_value(wasmtime_me_get_state(self.handle, index), "get-state")
}

///|
pub fn WasmMeComponent::get_derivative(
  self : WasmMeComponent,
  index : Int32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  self.read_value(
    wasmtime_me_get_derivative(self.handle, index),
    "get-derivative",
  )
}

///|
pub fn WasmMeComponent::get_indicator(
  self : WasmMeComponent,
  index : Int32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  self.read_value(
    wasmtime_me_get_indicator(self.handle, index),
    "get-indicator",
  )
}

///|
pub fn WasmMeComponent::get_nominal(
  self : WasmMeComponent,
  index : Int32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  self.read_value(wasmtime_me_get_nominal(self.handle, index), "get-nominal")
}

///|
pub fn WasmMeComponent::completed_step(
  self : WasmMeComponent,
  no_state_prior : Bool,
) -> (Bool, Bool) raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let flags = wasmtime_me_completed_step(
    self.handle,
    if no_state_prior {
      1
    } else {
      0
    },
  )
  if flags < 0 {
    raise WasmtimeError(message="completed-integrator-step: " + me_error_text())
  }
  ((flags & 1) != 0, (flags & 2) != 0)
}

///|
pub fn WasmMeComponent::update_discrete_states(
  self : WasmMeComponent,
) -> @fmi.EventInfo raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let flags = wasmtime_me_update_discrete(self.handle)
  if flags < 0 {
    raise WasmtimeError(message="update-discrete-states: " + me_error_text())
  }
  {
    new_discrete_states_needed: (flags & 1) != 0,
    terminate_simulation: (flags & 2) != 0,
    nominals_changed: (flags & 4) != 0,
    states_changed: (flags & 8) != 0,
    next_event_time_defined: (flags & 16) != 0,
    next_event_time: wasmtime_me_next_event_time(self.handle),
  }
}

///|
pub fn WasmMeComponent::set_real(
  self : WasmMeComponent,
  reference : UInt32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_real(self.handle, reference, value), "set-float64")
}

///|
pub fn WasmMeComponent::get_real(
  self : WasmMeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  self.read_value(wasmtime_me_get_real(self.handle, reference), "get-float64")
}

///|
pub fn WasmMeComponent::terminate(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_terminate(self.handle), "terminate")
}

///|
pub fn WasmMeComponent::close(self : WasmMeComponent) -> Unit {
  if !self.closed {
    wasmtime_me_close(self.handle)
    self.closed = true
  }
}

///|
extern "C" fn wasmtime_me_clock_updates(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_clock_updates"

///|
extern "C" fn wasmtime_me_lock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_lock_count"

///|
extern "C" fn wasmtime_me_unlock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_unlock_count"

///|
pub fn WasmMeComponent::callback_counts(
  self : WasmMeComponent,
) -> (Int32, Int32, Int32) {
  (
    wasmtime_me_clock_updates(self.handle),
    wasmtime_me_lock_count(self.handle),
    wasmtime_me_unlock_count(self.handle),
  )
}

///|
extern "C" fn wasmtime_me_set_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int32"

///|
extern "C" fn wasmtime_me_get_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_int32"

///|
pub fn WasmMeComponent::set_integer32(
  self : WasmMeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_int32(self.handle, reference, value), "set-int32")
}

///|
pub fn WasmMeComponent::get_integer32(
  self : WasmMeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_int32(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int32: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_debug_logging(
  handle : @c.Pointer[Unit],
  logging_on : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_debug_logging"

///|
extern "C" fn wasmtime_me_reset(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_reset"

///|
extern "C" fn wasmtime_me_enter_configuration(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_me_enter_configuration"

///|
extern "C" fn wasmtime_me_exit_configuration(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_me_exit_configuration"

///|
extern "C" fn wasmtime_me_enter_step(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_enter_step"

///|
extern "C" fn wasmtime_me_evaluate_discrete(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_me_evaluate_discrete"

///|
pub fn WasmMeComponent::set_debug_logging(
  self : WasmMeComponent,
  logging_on : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_debug_logging(self.handle, if logging_on { 1 } else { 0 }),
    "set-debug-logging",
  )
}

///|
pub fn WasmMeComponent::reset(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_reset(self.handle), "reset")
}

///|
pub fn WasmMeComponent::enter_configuration(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_enter_configuration(self.handle),
    "enter-configuration-mode",
  )
}

///|
pub fn WasmMeComponent::exit_configuration(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_exit_configuration(self.handle),
    "exit-configuration-mode",
  )
}

///|
pub fn WasmMeComponent::enter_step_mode(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_enter_step(self.handle), "enter-step-mode")
}

///|
pub fn WasmMeComponent::evaluate_discrete_states(
  self : WasmMeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_evaluate_discrete(self.handle),
    "evaluate-discrete-states",
  )
}

///|
extern "C" fn wasmtime_me_set_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_boolean"

///|
extern "C" fn wasmtime_me_get_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_boolean"

///|
pub fn WasmMeComponent::set_boolean(
  self : WasmMeComponent,
  reference : UInt32,
  value : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_boolean(self.handle, reference, if value { 1 } else { 0 }),
    "set-boolean",
  )
}

///|
pub fn WasmMeComponent::get_boolean(
  self : WasmMeComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_boolean(self.handle, reference)
  let message = me_error_text()
  if value < 0 || message.length() > 0 {
    raise WasmtimeError(message="get-boolean: " + message)
  }
  value == 1
}

///|
#borrow(text)
extern "C" fn wasmtime_me_set_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  text : Bytes,
) -> Int32 = "moonfmi_wasmtime_me_set_string"

///|
extern "C" fn wasmtime_me_get_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_me_get_string"

///|
#borrow(data)
extern "C" fn wasmtime_me_set_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  data : Bytes,
) -> Int32 = "moonfmi_wasmtime_me_set_binary"

///|
extern "C" fn wasmtime_me_get_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_me_get_binary"

///|
pub fn WasmMeComponent::set_string(
  self : WasmMeComponent,
  reference : UInt32,
  value : String,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_string(self.handle, reference, @utf8.encode(value)),
    "set-string",
  )
}

///|
pub fn WasmMeComponent::get_string(
  self : WasmMeComponent,
  reference : UInt32,
) -> String raise WasmtimeError {
  self.require_open()
  @utf8.decode_lossy(
    wasmtime_me_get_string(self.handle, reference).exact_view(),
  )
}

///|
pub fn WasmMeComponent::set_binary(
  self : WasmMeComponent,
  reference : UInt32,
  value : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_binary(self.handle, reference, value), "set-binary")
}

///|
pub fn WasmMeComponent::get_binary(
  self : WasmMeComponent,
  reference : UInt32,
) -> Bytes raise WasmtimeError {
  self.require_open()
  wasmtime_me_get_binary(self.handle, reference)
}

///|
extern "C" fn wasmtime_me_set_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int8"

///|
extern "C" fn wasmtime_me_get_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_int8"

///|
pub fn WasmMeComponent::set_int8(
  self : WasmMeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_int8(self.handle, reference, value), "set-int8")
}

///|
pub fn WasmMeComponent::get_int8(
  self : WasmMeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_int8(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int8: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int16"

///|
extern "C" fn wasmtime_me_get_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_int16"

///|
pub fn WasmMeComponent::set_int16(
  self : WasmMeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_int16(self.handle, reference, value), "set-int16")
}

///|
pub fn WasmMeComponent::get_int16(
  self : WasmMeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_int16(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int16: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_me_set_int64"

///|
extern "C" fn wasmtime_me_get_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_me_get_int64"

///|
pub fn WasmMeComponent::set_int64(
  self : WasmMeComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_int64(self.handle, reference, value), "set-int64")
}

///|
pub fn WasmMeComponent::get_int64(
  self : WasmMeComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_int64(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-int64: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint8"

///|
extern "C" fn wasmtime_me_get_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint8"

///|
pub fn WasmMeComponent::set_uint8(
  self : WasmMeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_uint8(self.handle, reference, value.reinterpret_as_int()),
    "set-uint8",
  )
}

///|
pub fn WasmMeComponent::get_uint8(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_uint8(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint8: " + message)
  }
  value.reinterpret_as_uint()
}

///|
extern "C" fn wasmtime_me_set_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint16"

///|
extern "C" fn wasmtime_me_get_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint16"

///|
pub fn WasmMeComponent::set_uint16(
  self : WasmMeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_uint16(self.handle, reference, value.reinterpret_as_int()),
    "set-uint16",
  )
}

///|
pub fn WasmMeComponent::get_uint16(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_uint16(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint16: " + message)
  }
  value.reinterpret_as_uint()
}

///|
extern "C" fn wasmtime_me_set_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_me_set_uint32"

///|
extern "C" fn wasmtime_me_get_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int64 = "moonfmi_wasmtime_me_get_uint32"

///|
extern "C" fn wasmtime_me_set_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt64,
) -> Int32 = "moonfmi_wasmtime_me_set_uint64"

///|
extern "C" fn wasmtime_me_get_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_me_get_uint64"

///|
extern "C" fn wasmtime_me_set_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Float,
) -> Int32 = "moonfmi_wasmtime_me_set_float32"

///|
extern "C" fn wasmtime_me_get_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Float = "moonfmi_wasmtime_me_get_float32"

///|
pub fn WasmMeComponent::set_uint32(
  self : WasmMeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_uint32(
      self.handle,
      reference,
      value.reinterpret_as_int().to_int64(),
    ),
    "set-uint32",
  )
}

///|
pub fn WasmMeComponent::get_uint32(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_uint32(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint32: " + message)
  }
  value.to_int().reinterpret_as_uint()
}

///|
pub fn WasmMeComponent::set_uint64(
  self : WasmMeComponent,
  reference : UInt32,
  value : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(wasmtime_me_set_uint64(self.handle, reference, value), "set-uint64")
}

///|
pub fn WasmMeComponent::get_uint64(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_uint64(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-uint64: " + message)
  }
  value
}

///|
pub fn WasmMeComponent::set_float32(
  self : WasmMeComponent,
  reference : UInt32,
  value : Float,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_float32(self.handle, reference, value),
    "set-float32",
  )
}

///|
pub fn WasmMeComponent::get_float32(
  self : WasmMeComponent,
  reference : UInt32,
) -> Float raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_get_float32(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-float32: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_dependency_count(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_me_dependency_count"

///|
extern "C" fn wasmtime_me_directional_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_me_directional_derivative"

///|
extern "C" fn wasmtime_me_adjoint_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_me_adjoint_derivative"

///|
pub fn WasmMeComponent::dependency_count(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt64 {
  wasmtime_me_dependency_count(self.handle, reference)
}

///|
pub fn WasmMeComponent::directional_derivative(
  self : WasmMeComponent,
  seed : Double,
) -> Double {
  wasmtime_me_directional_derivative(self.handle, seed)
}

///|
pub fn WasmMeComponent::adjoint_derivative(
  self : WasmMeComponent,
  seed : Double,
) -> Double {
  wasmtime_me_adjoint_derivative(self.handle, seed)
}

///|
extern "C" fn wasmtime_me_count_states(handle : @c.Pointer[Unit]) -> UInt64 = "moonfmi_wasmtime_me_count_states"

///|
extern "C" fn wasmtime_me_count_indicators(handle : @c.Pointer[Unit]) -> UInt64 = "moonfmi_wasmtime_me_count_indicators"

///|
extern "C" fn wasmtime_me_output_derivative(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  order : UInt32,
) -> Double = "moonfmi_wasmtime_me_output_derivative"

///|
pub fn WasmMeComponent::state_count(self : WasmMeComponent) -> UInt64 {
  wasmtime_me_count_states(self.handle)
}

///|
pub fn WasmMeComponent::indicator_count(self : WasmMeComponent) -> UInt64 {
  wasmtime_me_count_indicators(self.handle)
}

///|
pub fn WasmMeComponent::output_derivative(
  self : WasmMeComponent,
  reference : UInt32,
  order : UInt32,
) -> Double {
  wasmtime_me_output_derivative(self.handle, reference, order)
}

///|
#borrow(out)
extern "C" fn wasmtime_me_save_state(
  handle : @c.Pointer[Unit],
  out : Bytes,
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_save_state"

///|
#borrow(data)
extern "C" fn wasmtime_me_restore_state(
  handle : @c.Pointer[Unit],
  data : Bytes,
  length : Int32,
) -> Int32 = "moonfmi_wasmtime_me_restore_state"

///|
pub fn WasmMeComponent::save_state(
  self : WasmMeComponent,
) -> Bytes raise WasmtimeError {
  self.require_open()
  let buffer = Bytes::make(1024, (0).to_byte())
  let length = wasmtime_me_save_state(self.handle, buffer, buffer.length())
  if length < 0 {
    raise WasmtimeError(message="get-fmu-state: " + me_error_text())
  }
  Bytes::from_iter(buffer.iter().take(length.to_int()))
}

///|
pub fn WasmMeComponent::restore_state(
  self : WasmMeComponent,
  state : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_restore_state(self.handle, state, state.length()),
    "set-fmu-state",
  )
}

///|
extern "C" fn wasmtime_me_set_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  shift : Double,
) -> Int32 = "moonfmi_wasmtime_me_set_shift_decimal"

///|
extern "C" fn wasmtime_me_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_me_shift_decimal"

///|
pub fn WasmMeComponent::set_shift_decimal(
  self : WasmMeComponent,
  reference : UInt32,
  shift : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_shift_decimal(self.handle, reference, shift),
    "set-shift-decimal",
  )
}

///|
pub fn WasmMeComponent::shift_decimal(
  self : WasmMeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_shift_decimal(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-shift-decimal: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_interval_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  interval : Double,
) -> Int32 = "moonfmi_wasmtime_me_set_interval_decimal"

///|
extern "C" fn wasmtime_me_interval_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_me_interval_decimal"

///|
pub fn WasmMeComponent::set_interval_decimal(
  self : WasmMeComponent,
  reference : UInt32,
  interval : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_interval_decimal(self.handle, reference, interval),
    "set-interval-decimal",
  )
}

///|
pub fn WasmMeComponent::interval_decimal(
  self : WasmMeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_me_interval_decimal(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-interval-decimal: " + message)
  }
  value
}

///|
extern "C" fn wasmtime_me_set_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Int32 = "moonfmi_wasmtime_me_set_shift_fraction"

///|
extern "C" fn wasmtime_me_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_me_shift_fraction"

///|
extern "C" fn wasmtime_me_shift_resolution(handle : @c.Pointer[Unit]) -> UInt64 = "moonfmi_wasmtime_me_shift_resolution"

///|
extern "C" fn wasmtime_me_set_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Int32 = "moonfmi_wasmtime_me_set_interval_fraction"

///|
extern "C" fn wasmtime_me_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_me_interval_fraction"

///|
pub fn WasmMeComponent::set_shift_fraction(
  self : WasmMeComponent,
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_shift_fraction(self.handle, reference, counter, resolution),
    "set-shift-fraction",
  )
}

///|
pub fn WasmMeComponent::shift_fraction(
  self : WasmMeComponent,
  reference : UInt32,
) -> (UInt64, UInt64) raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let counter = wasmtime_me_shift_fraction(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-shift-fraction: " + message)
  }
  (counter, wasmtime_me_shift_resolution(self.handle))
}

///|
pub fn WasmMeComponent::set_interval_fraction(
  self : WasmMeComponent,
  reference : UInt32,
  counter : UInt64,
  resolution : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_interval_fraction(
      self.handle,
      reference,
      counter,
      resolution,
    ),
    "set-interval-fraction",
  )
}

///|
pub fn WasmMeComponent::interval_fraction(
  self : WasmMeComponent,
  reference : UInt32,
) -> UInt64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let counter = wasmtime_me_interval_fraction(self.handle, reference)
  let message = me_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-interval-fraction: " + message)
  }
  counter
}

///|
extern "C" fn wasmtime_me_first_dependency(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_me_first_dependency"

///|
pub fn WasmMeComponent::first_dependency(
  self : WasmMeComponent,
  reference : UInt32,
) -> String {
  @utf8.decode_lossy(
    wasmtime_me_first_dependency(self.handle, reference).exact_view(),
  )
}
