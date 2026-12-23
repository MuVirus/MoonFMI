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
#borrow(categories)
extern "C" fn wasmtime_me_set_debug_logging(
  handle : @c.Pointer[Unit],
  logging_on : Int32,
  categories : Bytes,
  count : Int32,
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
  categories~ : Array[String] = [],
) -> Unit raise WasmtimeError {
  self.require_open()
  let packed = wasm_pack_categories(categories)
  me_check(
    wasmtime_me_set_debug_logging(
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

// List-shaped channels. The WIT takes `list<value-reference>` plus `list<T>`
// and returns `list<T>`; one reference may cover several values (array
// variables), so `n_values` defaults to the reference count.

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_float64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_float64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_float64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_float64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_float32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_float32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_float32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_float32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_int8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int8_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_int8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_int8_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_int16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int16_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_int16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_int16_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_int32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_int32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_int32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_int64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_int64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_int64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_int64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_uint8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint8_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_uint8_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint8_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_uint16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint16_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_uint16_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint16_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_uint32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint32_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_uint32_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint32_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_uint64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_uint64_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_uint64_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[UInt64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_uint64_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_boolean_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_boolean_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_boolean_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_boolean_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_clock_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Int32],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_clock_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_clock_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_clock_values"

///|
pub fn WasmMeComponent::set_float64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-float64: empty references or values")
  }
  me_check(
    wasmtime_me_set_float64_values(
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
pub fn WasmMeComponent::get_float64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-float64")
  let out : FixedArray[Double] = FixedArray::make(capacity, 0.0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_float64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-float64: " + me_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmMeComponent::set_float32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-float32: empty references or values")
  }
  me_check(
    wasmtime_me_set_float32_values(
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
pub fn WasmMeComponent::get_float32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-float32")
  let out : FixedArray[Double] = FixedArray::make(capacity, 0.0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_float32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-float32: " + me_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmMeComponent::set_int8_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int8: empty references or values")
  }
  me_check(
    wasmtime_me_set_int8_values(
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
pub fn WasmMeComponent::get_int8_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int8")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_int8_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int8: " + me_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmMeComponent::set_int16_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int16: empty references or values")
  }
  me_check(
    wasmtime_me_set_int16_values(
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
pub fn WasmMeComponent::get_int16_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int16")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_int16_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int16: " + me_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmMeComponent::set_int32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Int32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int32: empty references or values")
  }
  me_check(
    wasmtime_me_set_int32_values(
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
pub fn WasmMeComponent::get_int32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int32")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_int32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int32: " + me_error_text())
  }
  wasm_batch_out_int32(out, count)
}

///|
pub fn WasmMeComponent::set_int64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Int64],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-int64: empty references or values")
  }
  me_check(
    wasmtime_me_set_int64_values(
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
pub fn WasmMeComponent::get_int64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Int64] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-int64")
  let out : FixedArray[Int64] = FixedArray::make(capacity, 0L)
  wasmtime_clear_error()
  let count = wasmtime_me_get_int64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-int64: " + me_error_text())
  }
  wasm_batch_out_int64(out, count)
}

///|
pub fn WasmMeComponent::set_uint8_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint8: empty references or values")
  }
  me_check(
    wasmtime_me_set_uint8_values(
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
pub fn WasmMeComponent::get_uint8_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint8")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_me_get_uint8_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint8: " + me_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmMeComponent::set_uint16_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint16: empty references or values")
  }
  me_check(
    wasmtime_me_set_uint16_values(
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
pub fn WasmMeComponent::get_uint16_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint16")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_me_get_uint16_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint16: " + me_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmMeComponent::set_uint32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[UInt32],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint32: empty references or values")
  }
  me_check(
    wasmtime_me_set_uint32_values(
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
pub fn WasmMeComponent::get_uint32_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt32] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint32")
  let out : FixedArray[UInt32] = FixedArray::make(capacity, 0U)
  wasmtime_clear_error()
  let count = wasmtime_me_get_uint32_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint32: " + me_error_text())
  }
  wasm_batch_out_uint32(out, count)
}

///|
pub fn WasmMeComponent::set_uint64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[UInt64],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-uint64: empty references or values")
  }
  me_check(
    wasmtime_me_set_uint64_values(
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
pub fn WasmMeComponent::get_uint64_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[UInt64] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-uint64")
  let out : FixedArray[UInt64] = FixedArray::make(capacity, 0UL)
  wasmtime_clear_error()
  let count = wasmtime_me_get_uint64_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-uint64: " + me_error_text())
  }
  wasm_batch_out_uint64(out, count)
}

///|
pub fn WasmMeComponent::set_boolean_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Bool],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let flags = wasm_batch_flags(values)
  if refs.length() == 0 || flags.length() == 0 {
    raise WasmtimeError(message="set-boolean: empty references or values")
  }
  me_check(
    wasmtime_me_set_boolean_values(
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
pub fn WasmMeComponent::get_boolean_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  n_values~ : Int32? = None,
) -> Array[Bool] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let capacity = wasm_batch_capacity(references, n_values, "get-boolean")
  let out : FixedArray[Int32] = FixedArray::make(capacity, 0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_boolean_values(
    self.handle,
    refs,
    refs.length(),
    out,
    capacity,
  )
  if count < 0 {
    raise WasmtimeError(message="get-boolean: " + me_error_text())
  }
  wasm_batch_out_booleans(out, count)
}

///|
pub fn WasmMeComponent::set_clock(
  self : WasmMeComponent,
  reference : UInt32,
  active : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  me_check(
    wasmtime_me_set_clock_values(
      self.handle,
      FixedArray::from_array([reference]),
      1,
      wasm_batch_flags([active]),
      1,
    ),
    "set-clock",
  )
}

///|
pub fn WasmMeComponent::get_clock(
  self : WasmMeComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  let values = self.get_clock_values([reference])
  values.length() > 0 && values[0]
}

///|
pub fn WasmMeComponent::set_clock_values(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Bool],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let flags = wasm_batch_flags(values)
  if refs.length() == 0 || flags.length() == 0 {
    raise WasmtimeError(message="set-clock: empty references or values")
  }
  me_check(
    wasmtime_me_set_clock_values(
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
pub fn WasmMeComponent::get_clock_values(
  self : WasmMeComponent,
  references : Array[UInt32],
) -> Array[Bool] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-clock: empty references")
  }
  let out : FixedArray[Int32] = FixedArray::make(refs.length(), 0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_clock_values(
    self.handle,
    refs,
    refs.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-clock: " + me_error_text())
  }
  wasm_batch_out_booleans(out, count)
}

///|
/// `list<string>` is one string per reference (no array variables), so the
/// batch form is a single call per reference.
pub fn WasmMeComponent::set_string_values(
  self : WasmMeComponent,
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
pub fn WasmMeComponent::get_string_values(
  self : WasmMeComponent,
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
pub fn WasmMeComponent::set_binary_values(
  self : WasmMeComponent,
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
pub fn WasmMeComponent::get_binary_values(
  self : WasmMeComponent,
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
extern "C" fn wasmtime_me_directional_derivative_values(
  handle : @c.Pointer[Unit],
  unknowns : FixedArray[UInt32],
  n_unknowns : Int32,
  knowns : FixedArray[UInt32],
  n_knowns : Int32,
  seed : FixedArray[Double],
  n_seed : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_directional_derivative_values"

///|
#borrow(unknowns, knowns, seed, out)
extern "C" fn wasmtime_me_adjoint_derivative_values(
  handle : @c.Pointer[Unit],
  unknowns : FixedArray[UInt32],
  n_unknowns : Int32,
  knowns : FixedArray[UInt32],
  n_knowns : Int32,
  seed : FixedArray[Double],
  n_seed : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_adjoint_derivative_values"

///|
pub fn WasmMeComponent::directional_derivative_values(
  self : WasmMeComponent,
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
  let count = wasmtime_me_directional_derivative_values(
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
    raise WasmtimeError(message="directional-derivative: " + me_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmMeComponent::adjoint_derivative_values(
  self : WasmMeComponent,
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
  let count = wasmtime_me_adjoint_derivative_values(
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
    raise WasmtimeError(message="adjoint-derivative: " + me_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_shift_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_shift_decimal_values"

///|
#borrow(references, out)
extern "C" fn wasmtime_me_get_shift_decimal_values_read(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_shift_decimal_values"

///|
#borrow(references, values)
extern "C" fn wasmtime_me_set_interval_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  values : FixedArray[Double],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_interval_decimal_values"

///|
#borrow(references, out, qualifiers)
extern "C" fn wasmtime_me_get_interval_decimal_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  out : FixedArray[Double],
  qualifiers : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_interval_decimal_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_me_set_shift_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_shift_fraction_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_me_get_shift_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_shift_fraction_values"

///|
#borrow(references, counters, resolutions)
extern "C" fn wasmtime_me_set_interval_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  n_values : Int32,
) -> Int32 = "moonfmi_wasmtime_me_set_interval_fraction_values"

///|
#borrow(references, counters, resolutions, qualifiers)
extern "C" fn wasmtime_me_get_interval_fraction_values(
  handle : @c.Pointer[Unit],
  references : FixedArray[UInt32],
  n_references : Int32,
  counters : FixedArray[UInt64],
  resolutions : FixedArray[UInt64],
  qualifiers : FixedArray[Int32],
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_me_get_interval_fraction_values"

///|
pub fn WasmMeComponent::set_shift_decimals(
  self : WasmMeComponent,
  references : Array[UInt32],
  values : Array[Double],
) -> Unit raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  let vals = FixedArray::from_array(values)
  if refs.length() == 0 || vals.length() == 0 {
    raise WasmtimeError(message="set-shift-decimal: empty references or values")
  }
  if wasmtime_me_set_shift_decimal_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-shift-decimal: " + me_error_text())
  }
}

///|
pub fn WasmMeComponent::shift_decimals(
  self : WasmMeComponent,
  references : Array[UInt32],
) -> Array[Double] raise WasmtimeError {
  self.require_open()
  let refs = FixedArray::from_array(references)
  if refs.length() == 0 {
    raise WasmtimeError(message="get-shift-decimal: empty references")
  }
  let out : FixedArray[Double] = FixedArray::make(refs.length(), 0.0)
  wasmtime_clear_error()
  let count = wasmtime_me_get_shift_decimal_values_read(
    self.handle,
    refs,
    refs.length(),
    out,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-shift-decimal: " + me_error_text())
  }
  wasm_batch_out_doubles(out, count)
}

///|
pub fn WasmMeComponent::set_interval_decimals(
  self : WasmMeComponent,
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
  if wasmtime_me_set_interval_decimal_values(
      self.handle,
      refs,
      refs.length(),
      vals,
      vals.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-interval-decimal: " + me_error_text())
  }
}

///|
pub fn WasmMeComponent::interval_decimals(
  self : WasmMeComponent,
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
  let count = wasmtime_me_get_interval_decimal_values(
    self.handle,
    refs,
    refs.length(),
    out,
    qualifiers,
    out.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-interval-decimal: " + me_error_text())
  }
  let result : Array[(Double, @fmi.IntervalQualifier)] = []
  for index = 0; index < count; index = index + 1 {
    result.push((out[index], wasm_interval_qualifier(qualifiers[index])))
  }
  result
}

///|
pub fn WasmMeComponent::set_shift_fractions(
  self : WasmMeComponent,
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
  if wasmtime_me_set_shift_fraction_values(
      self.handle,
      refs,
      refs.length(),
      counters,
      resolutions,
      fractions.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-shift-fraction: " + me_error_text())
  }
}

///|
pub fn WasmMeComponent::shift_fractions(
  self : WasmMeComponent,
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
  let count = wasmtime_me_get_shift_fraction_values(
    self.handle,
    refs,
    refs.length(),
    counters,
    resolutions,
    refs.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-shift-fraction: " + me_error_text())
  }
  let result : Array[(UInt64, UInt64)] = []
  for index = 0; index < count; index = index + 1 {
    result.push((counters[index], resolutions[index]))
  }
  result
}

///|
pub fn WasmMeComponent::set_interval_fractions(
  self : WasmMeComponent,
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
  if wasmtime_me_set_interval_fraction_values(
      self.handle,
      refs,
      refs.length(),
      counters,
      resolutions,
      fractions.length(),
    ) !=
    0 {
    raise WasmtimeError(message="set-interval-fraction: " + me_error_text())
  }
}

///|
pub fn WasmMeComponent::interval_fractions(
  self : WasmMeComponent,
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
  let count = wasmtime_me_get_interval_fraction_values(
    self.handle,
    refs,
    refs.length(),
    counters,
    resolutions,
    qualifiers,
    refs.length(),
  )
  if count < 0 {
    raise WasmtimeError(message="get-interval-fraction: " + me_error_text())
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
