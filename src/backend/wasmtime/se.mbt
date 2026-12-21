///|
/// Scheduled-execution driver over the wasmtime C API (LS-WASM
/// `fmi:fmi3/scheduled-execution`).
pub struct WasmSeComponent {
  handle : @c.Pointer[Unit]
  mut closed : Bool
}

///|
#borrow(path, common_name, se_name, callbacks_name, instantiation_token)
extern "C" fn wasmtime_open_se(
  path : Bytes,
  common_name : Bytes,
  se_name : Bytes,
  callbacks_name : Bytes,
  log_sink : (Int32, Bytes) -> Unit,
  log_deliver : FuncRef[((Int32, Bytes) -> Unit, Int32, Bytes) -> Unit],
  instantiation_token : Bytes,
) -> @c.Pointer[Unit] = "moonfmi_wasmtime_open_se"

///|
extern "C" fn wasmtime_se_initialize(
  handle : @c.Pointer[Unit],
  start : Double,
  stop : Double,
) -> Int32 = "moonfmi_wasmtime_se_initialize"

///|
extern "C" fn wasmtime_se_set_clock(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  active : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_clock"

///|
extern "C" fn wasmtime_se_get_clock(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_clock"

///|
extern "C" fn wasmtime_se_activate(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  activation_time : Double,
) -> Int32 = "moonfmi_wasmtime_se_activate"

///|
extern "C" fn wasmtime_se_interval(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_interval"

///|
extern "C" fn wasmtime_se_interval_value(handle : @c.Pointer[Unit]) -> Double = "moonfmi_wasmtime_se_interval_value"

///|
extern "C" fn wasmtime_se_interval_qualifier(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_se_interval_qualifier"

///|
extern "C" fn wasmtime_se_set_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_se_set_real"

///|
extern "C" fn wasmtime_se_get_real(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Double = "moonfmi_wasmtime_se_get_real"

///|
extern "C" fn wasmtime_se_clock_updates(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_clock_updates"

///|
extern "C" fn wasmtime_se_lock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_lock_count"

///|
extern "C" fn wasmtime_se_unlock_count(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_unlock_count"

///|
extern "C" fn wasmtime_se_terminate(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_terminate"

///|
extern "C" fn wasmtime_se_close(handle : @c.Pointer[Unit]) -> Unit = "moonfmi_wasmtime_se_close"

///|
fn se_error_text() -> String {
  @utf8.decode_lossy(wasmtime_last_error().exact_view())
}

///|
fn se_check(status : Int32, what : String) -> Unit raise WasmtimeError {
  if status != 0 {
    raise WasmtimeError(message=what + ": " + se_error_text())
  }
}

///|
pub fn WasmSeComponent::open(
  path~ : String,
  common_name~ : String = "fmi:fmi3/common@3.0.0",
  se_name~ : String = "fmi:fmi3/scheduled-execution@3.0.0",
  callbacks_name~ : String = "fmi:fmi3/callbacks@3.0.0",
  on_log~ : ((Int32, String) -> Unit)? = None,
  instantiation_token~ : String = "",
) -> WasmSeComponent raise WasmtimeError {
  let sink : (Int32, Bytes) -> Unit = fn(level, message) {
    match on_log {
      Some(callback) =>
        callback(level, @utf8.decode_lossy(message.exact_view()))
      None => ()
    }
  }
  let handle = wasmtime_open_se(
    @utf8.encode(path),
    @utf8.encode(common_name),
    @utf8.encode(se_name),
    @utf8.encode(callbacks_name),
    sink,
    fn(deliver, level, message) { deliver(level, message) },
    @utf8.encode(instantiation_token),
  )
  if handle.is_null() {
    raise WasmtimeError(message=se_error_text())
  }
  { handle, closed: false, }
}

///|
fn WasmSeComponent::require_open(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  if self.closed {
    raise WasmtimeError(message="component handle is already closed")
  }
}

///|
pub fn WasmSeComponent::initialize(
  self : WasmSeComponent,
  start : Double,
  stop : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_initialize(self.handle, start, stop), "initialize")
}

///|
pub fn WasmSeComponent::set_clock(
  self : WasmSeComponent,
  reference : UInt32,
  active : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_clock(self.handle, reference, if active { 1 } else { 0 }),
    "set-clock",
  )
}

///|
pub fn WasmSeComponent::get_clock(
  self : WasmSeComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_se_get_clock(self.handle, reference)
  let message = se_error_text()
  if value < 0 || message.length() > 0 {
    raise WasmtimeError(message="get-clock: " + message)
  }
  value == 1
}

///|
pub fn WasmSeComponent::activate(
  self : WasmSeComponent,
  reference : UInt32,
  time : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_activate(self.handle, reference, time),
    "activate-model-partition",
  )
}

///|
pub fn WasmSeComponent::interval(
  self : WasmSeComponent,
  reference : UInt32,
) -> (Double, @fmi.IntervalQualifier)? raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_interval(self.handle, reference)
  let message = se_error_text()
  if status != 0 || message.length() > 0 {
    raise WasmtimeError(message="get-interval: " + message)
  }
  let value = wasmtime_se_interval_value(self.handle)
  match wasmtime_se_interval_qualifier(self.handle) {
    1 => Some((value, @fmi.IntervalQualifier::Unchanged))
    2 => Some((value, @fmi.IntervalQualifier::Changed))
    _ => None
  }
}

///|
pub fn WasmSeComponent::set_real(
  self : WasmSeComponent,
  reference : UInt32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_real(self.handle, reference, value), "set-float64")
}

///|
pub fn WasmSeComponent::get_real(
  self : WasmSeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let value = wasmtime_se_get_real(self.handle, reference)
  let message = se_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-float64: " + message)
  }
  value
}

///|
pub fn WasmSeComponent::callback_counts(
  self : WasmSeComponent,
) -> (Int32, Int32, Int32) {
  (
    wasmtime_se_clock_updates(self.handle),
    wasmtime_se_lock_count(self.handle),
    wasmtime_se_unlock_count(self.handle),
  )
}

///|
pub fn WasmSeComponent::terminate(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_terminate(self.handle), "terminate")
}

///|
pub fn WasmSeComponent::close(self : WasmSeComponent) -> Unit {
  if !self.closed {
    wasmtime_se_close(self.handle)
    self.closed = true
  }
}

///|
extern "C" fn wasmtime_se_set_debug_logging(
  handle : @c.Pointer[Unit],
  logging_on : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_debug_logging"

///|
extern "C" fn wasmtime_se_reset(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_reset"

///|
extern "C" fn wasmtime_se_enter_event(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_enter_event"

///|
extern "C" fn wasmtime_se_update_discrete(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_update_discrete"

///|
extern "C" fn wasmtime_se_next_event_time(handle : @c.Pointer[Unit]) -> Double = "moonfmi_wasmtime_se_next_event_time"

///|
extern "C" fn wasmtime_se_evaluate_discrete(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_evaluate_discrete"

///|
extern "C" fn wasmtime_se_enter_configuration(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_se_enter_configuration"

///|
extern "C" fn wasmtime_se_exit_configuration(
  handle : @c.Pointer[Unit],
) -> Int32 = "moonfmi_wasmtime_se_exit_configuration"

///|
pub fn WasmSeComponent::set_debug_logging(
  self : WasmSeComponent,
  logging_on : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_debug_logging(self.handle, if logging_on { 1 } else { 0 }),
    "set-debug-logging",
  )
}

///|
pub fn WasmSeComponent::reset(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_reset(self.handle), "reset")
}

///|
pub fn WasmSeComponent::enter_event_mode(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_enter_event(self.handle), "enter-event-mode")
}

///|
pub fn WasmSeComponent::update_discrete_states(
  self : WasmSeComponent,
) -> @fmi.EventInfo raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let flags = wasmtime_se_update_discrete(self.handle)
  if flags < 0 {
    raise WasmtimeError(message="update-discrete-states: " + se_error_text())
  }
  {
    new_discrete_states_needed: (flags & 1) != 0,
    terminate_simulation: (flags & 2) != 0,
    nominals_changed: (flags & 4) != 0,
    states_changed: (flags & 8) != 0,
    next_event_time_defined: (flags & 16) != 0,
    next_event_time: wasmtime_se_next_event_time(self.handle),
  }
}

///|
pub fn WasmSeComponent::evaluate_discrete_states(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_evaluate_discrete(self.handle),
    "evaluate-discrete-states",
  )
}

///|
pub fn WasmSeComponent::enter_configuration(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_enter_configuration(self.handle),
    "enter-configuration-mode",
  )
}

///|
pub fn WasmSeComponent::exit_configuration(
  self : WasmSeComponent,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_exit_configuration(self.handle),
    "exit-configuration-mode",
  )
}

///|
extern "C" fn wasmtime_se_set_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  shift : Double,
) -> Int32 = "moonfmi_wasmtime_se_set_shift_decimal"

///|
extern "C" fn wasmtime_se_get_shift_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_shift_decimal"

///|
extern "C" fn wasmtime_se_set_interval_decimal(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  interval : Double,
) -> Int32 = "moonfmi_wasmtime_se_set_interval_decimal"

///|
extern "C" fn wasmtime_se_set_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt32,
  resolution : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_set_shift_fraction"

///|
extern "C" fn wasmtime_se_get_shift_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_shift_fraction"

///|
extern "C" fn wasmtime_se_set_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt32,
  resolution : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_set_interval_fraction"

///|
extern "C" fn wasmtime_se_get_interval_fraction(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_interval_fraction"

///|
extern "C" fn wasmtime_se_last_f64(handle : @c.Pointer[Unit]) -> Double = "moonfmi_wasmtime_se_last_f64"

///|
extern "C" fn wasmtime_se_last_value(handle : @c.Pointer[Unit]) -> UInt32 = "moonfmi_wasmtime_se_last_value"

///|
extern "C" fn wasmtime_se_last_resolution(handle : @c.Pointer[Unit]) -> UInt32 = "moonfmi_wasmtime_se_last_resolution"

///|
extern "C" fn wasmtime_se_last_qualifier(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_last_qualifier"

///|
pub fn WasmSeComponent::set_shift_decimal(
  self : WasmSeComponent,
  reference : UInt32,
  shift : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_shift_decimal(self.handle, reference, shift),
    "set-shift-decimal",
  )
}

///|
pub fn WasmSeComponent::get_shift_decimal(
  self : WasmSeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_get_shift_decimal(self.handle, reference)
  if status != 0 {
    raise WasmtimeError(message="get-shift-decimal: " + se_error_text())
  }
  wasmtime_se_last_f64(self.handle)
}

///|
pub fn WasmSeComponent::set_interval_decimal(
  self : WasmSeComponent,
  reference : UInt32,
  interval : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_interval_decimal(self.handle, reference, interval),
    "set-interval-decimal",
  )
}

///|
pub fn WasmSeComponent::set_shift_fraction(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt32,
  resolution : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_shift_fraction(self.handle, reference, value, resolution),
    "set-shift-fraction",
  )
}

///|
pub fn WasmSeComponent::get_shift_fraction(
  self : WasmSeComponent,
  reference : UInt32,
) -> (UInt32, UInt32) raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_get_shift_fraction(self.handle, reference)
  if status != 0 {
    raise WasmtimeError(message="get-shift-fraction: " + se_error_text())
  }
  (
    wasmtime_se_last_value(self.handle),
    wasmtime_se_last_resolution(self.handle),
  )
}

///|
pub fn WasmSeComponent::set_interval_fraction(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt32,
  resolution : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_interval_fraction(self.handle, reference, value, resolution),
    "set-interval-fraction",
  )
}

///|
pub fn WasmSeComponent::get_interval_fraction(
  self : WasmSeComponent,
  reference : UInt32,
) -> (UInt32, UInt32, Int32) raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_get_interval_fraction(self.handle, reference)
  if status != 0 {
    raise WasmtimeError(message="get-interval-fraction: " + se_error_text())
  }
  (
    wasmtime_se_last_value(self.handle),
    wasmtime_se_last_resolution(self.handle),
    wasmtime_se_last_qualifier(self.handle),
  )
}

///|
extern "C" fn wasmtime_se_set_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_boolean"

///|
extern "C" fn wasmtime_se_get_boolean(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_boolean"

///|
extern "C" fn wasmtime_se_set_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_int32"

///|
extern "C" fn wasmtime_se_get_int32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_int32"

///|
extern "C" fn wasmtime_se_last_int32(handle : @c.Pointer[Unit]) -> Int32 = "moonfmi_wasmtime_se_last_int32"

///|
pub fn WasmSeComponent::set_boolean(
  self : WasmSeComponent,
  reference : UInt32,
  value : Bool,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_boolean(self.handle, reference, if value { 1 } else { 0 }),
    "set-boolean",
  )
}

///|
pub fn WasmSeComponent::get_boolean(
  self : WasmSeComponent,
  reference : UInt32,
) -> Bool raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_get_boolean(self.handle, reference)
  if status < 0 {
    raise WasmtimeError(message="get-boolean: " + se_error_text())
  }
  status != 0
}

///|
pub fn WasmSeComponent::set_int32(
  self : WasmSeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_int32(self.handle, reference, value), "set-int32")
}

///|
pub fn WasmSeComponent::get_int32(
  self : WasmSeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let status = wasmtime_se_get_int32(self.handle, reference)
  if status != 0 {
    raise WasmtimeError(message="get-int32: " + se_error_text())
  }
  wasmtime_se_last_int32(self.handle)
}

///|
extern "C" fn wasmtime_se_set_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int64,
) -> Int32 = "moonfmi_wasmtime_se_set_int64"

///|
extern "C" fn wasmtime_se_get_int64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_int64"

///|
extern "C" fn wasmtime_se_last_s64(handle : @c.Pointer[Unit]) -> Int64 = "moonfmi_wasmtime_se_last_s64"

///|
extern "C" fn wasmtime_se_set_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_set_uint32"

///|
extern "C" fn wasmtime_se_get_uint32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_uint32"

///|
extern "C" fn wasmtime_se_set_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt64,
) -> Int32 = "moonfmi_wasmtime_se_set_uint64"

///|
extern "C" fn wasmtime_se_get_uint64(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_uint64"

///|
extern "C" fn wasmtime_se_last_u64(handle : @c.Pointer[Unit]) -> UInt64 = "moonfmi_wasmtime_se_last_u64"

///|
extern "C" fn wasmtime_se_set_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Double,
) -> Int32 = "moonfmi_wasmtime_se_set_float32"

///|
extern "C" fn wasmtime_se_get_float32(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_float32"

///|
pub fn WasmSeComponent::set_int64(
  self : WasmSeComponent,
  reference : UInt32,
  value : Int64,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_int64(self.handle, reference, value), "set-int64")
}

///|
pub fn WasmSeComponent::get_int64(
  self : WasmSeComponent,
  reference : UInt32,
) -> Int64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_int64(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-int64: " + se_error_text())
  }
  wasmtime_se_last_s64(self.handle)
}

///|
pub fn WasmSeComponent::set_uint32(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_uint32(self.handle, reference, value), "set-uint32")
}

///|
pub fn WasmSeComponent::get_uint32(
  self : WasmSeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_uint32(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-uint32: " + se_error_text())
  }
  wasmtime_se_last_value(self.handle)
}

///|
pub fn WasmSeComponent::set_uint64(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt64,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_uint64(self.handle, reference, value), "set-uint64")
}

///|
pub fn WasmSeComponent::get_uint64(
  self : WasmSeComponent,
  reference : UInt32,
) -> UInt64 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_uint64(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-uint64: " + se_error_text())
  }
  wasmtime_se_last_u64(self.handle)
}

///|
pub fn WasmSeComponent::set_float32(
  self : WasmSeComponent,
  reference : UInt32,
  value : Double,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_float32(self.handle, reference, value),
    "set-float32",
  )
}

///|
pub fn WasmSeComponent::get_float32(
  self : WasmSeComponent,
  reference : UInt32,
) -> Double raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_float32(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-float32: " + se_error_text())
  }
  wasmtime_se_last_f64(self.handle)
}

///|
extern "C" fn wasmtime_se_set_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_int8"

///|
extern "C" fn wasmtime_se_get_int8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_int8"

///|
extern "C" fn wasmtime_se_set_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_set_uint8"

///|
extern "C" fn wasmtime_se_get_uint8(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_uint8"

///|
extern "C" fn wasmtime_se_set_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : Int32,
) -> Int32 = "moonfmi_wasmtime_se_set_int16"

///|
extern "C" fn wasmtime_se_get_int16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_int16"

///|
extern "C" fn wasmtime_se_set_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  value : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_set_uint16"

///|
extern "C" fn wasmtime_se_get_uint16(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Int32 = "moonfmi_wasmtime_se_get_uint16"

///|
pub fn WasmSeComponent::set_int8(
  self : WasmSeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_int8(self.handle, reference, value), "set-int8")
}

///|
pub fn WasmSeComponent::get_int8(
  self : WasmSeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_int8(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-int8: " + se_error_text())
  }
  wasmtime_se_last_int32(self.handle)
}

///|
pub fn WasmSeComponent::set_uint8(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_uint8(self.handle, reference, value), "set-uint8")
}

///|
pub fn WasmSeComponent::get_uint8(
  self : WasmSeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_uint8(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-uint8: " + se_error_text())
  }
  wasmtime_se_last_value(self.handle)
}

///|
pub fn WasmSeComponent::set_int16(
  self : WasmSeComponent,
  reference : UInt32,
  value : Int32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_int16(self.handle, reference, value), "set-int16")
}

///|
pub fn WasmSeComponent::get_int16(
  self : WasmSeComponent,
  reference : UInt32,
) -> Int32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_int16(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-int16: " + se_error_text())
  }
  wasmtime_se_last_int32(self.handle)
}

///|
pub fn WasmSeComponent::set_uint16(
  self : WasmSeComponent,
  reference : UInt32,
  value : UInt32,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_uint16(self.handle, reference, value), "set-uint16")
}

///|
pub fn WasmSeComponent::get_uint16(
  self : WasmSeComponent,
  reference : UInt32,
) -> UInt32 raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  if wasmtime_se_get_uint16(self.handle, reference) != 0 {
    raise WasmtimeError(message="get-uint16: " + se_error_text())
  }
  wasmtime_se_last_value(self.handle)
}

///|
#borrow(text)
extern "C" fn wasmtime_se_set_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  text : Bytes,
) -> Int32 = "moonfmi_wasmtime_se_set_string"

///|
extern "C" fn wasmtime_se_get_string(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_se_get_string"

///|
#borrow(data)
extern "C" fn wasmtime_se_set_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  data : Bytes,
) -> Int32 = "moonfmi_wasmtime_se_set_binary"

///|
extern "C" fn wasmtime_se_get_binary(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> Bytes = "moonfmi_wasmtime_se_get_binary"

///|
pub fn WasmSeComponent::set_string(
  self : WasmSeComponent,
  reference : UInt32,
  text : String,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_set_string(self.handle, reference, @utf8.encode(text)),
    "set-string",
  )
}

///|
pub fn WasmSeComponent::get_string(
  self : WasmSeComponent,
  reference : UInt32,
) -> String raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let raw = wasmtime_se_get_string(self.handle, reference)
  let message = se_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-string: " + message)
  }
  @utf8.decode_lossy(raw)
}

///|
pub fn WasmSeComponent::set_binary(
  self : WasmSeComponent,
  reference : UInt32,
  data : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(wasmtime_se_set_binary(self.handle, reference, data), "set-binary")
}

///|
pub fn WasmSeComponent::get_binary(
  self : WasmSeComponent,
  reference : UInt32,
) -> Bytes raise WasmtimeError {
  self.require_open()
  wasmtime_clear_error()
  let raw = wasmtime_se_get_binary(self.handle, reference)
  let message = se_error_text()
  if message.length() > 0 {
    raise WasmtimeError(message="get-binary: " + message)
  }
  raw
}

///|
extern "C" fn wasmtime_se_dependency_count(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_se_dependency_count"

///|
extern "C" fn wasmtime_se_directional_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_se_directional_derivative"

///|
extern "C" fn wasmtime_se_adjoint_derivative(
  handle : @c.Pointer[Unit],
  seed : Double,
) -> Double = "moonfmi_wasmtime_se_adjoint_derivative"

///|
pub fn WasmSeComponent::dependency_count(
  self : WasmSeComponent,
  reference : UInt32,
) -> UInt64 {
  wasmtime_se_dependency_count(self.handle, reference)
}

///|
pub fn WasmSeComponent::directional_derivative(
  self : WasmSeComponent,
  seed : Double,
) -> Double {
  wasmtime_se_directional_derivative(self.handle, seed)
}

///|
pub fn WasmSeComponent::adjoint_derivative(
  self : WasmSeComponent,
  seed : Double,
) -> Double {
  wasmtime_se_adjoint_derivative(self.handle, seed)
}

///|
#borrow(out)
extern "C" fn wasmtime_se_save_state(
  handle : @c.Pointer[Unit],
  out : Bytes,
  capacity : Int32,
) -> Int32 = "moonfmi_wasmtime_se_save_state"

///|
#borrow(data)
extern "C" fn wasmtime_se_restore_state(
  handle : @c.Pointer[Unit],
  data : Bytes,
  length : Int32,
) -> Int32 = "moonfmi_wasmtime_se_restore_state"

///|
extern "C" fn wasmtime_se_count_states(handle : @c.Pointer[Unit]) -> UInt64 = "moonfmi_wasmtime_se_count_states"

///|
pub fn WasmSeComponent::save_state(
  self : WasmSeComponent,
) -> Bytes raise WasmtimeError {
  self.require_open()
  let buffer = Bytes::make(1024, (0).to_byte())
  let length = wasmtime_se_save_state(self.handle, buffer, buffer.length())
  if length < 0 {
    raise WasmtimeError(message="get-fmu-state: " + se_error_text())
  }
  Bytes::from_iter(buffer.iter().take(length.to_int()))
}

///|
pub fn WasmSeComponent::restore_state(
  self : WasmSeComponent,
  state : Bytes,
) -> Unit raise WasmtimeError {
  self.require_open()
  se_check(
    wasmtime_se_restore_state(self.handle, state, state.length()),
    "set-fmu-state",
  )
}

///|
pub fn WasmSeComponent::state_count(self : WasmSeComponent) -> UInt64 {
  wasmtime_se_count_states(self.handle)
}

///|
extern "C" fn wasmtime_se_output_derivative(
  handle : @c.Pointer[Unit],
  reference : UInt32,
  order : UInt32,
) -> Double = "moonfmi_wasmtime_se_output_derivative"

///|
pub fn WasmSeComponent::output_derivative(
  self : WasmSeComponent,
  reference : UInt32,
  order : UInt32,
) -> Double {
  wasmtime_se_output_derivative(self.handle, reference, order)
}

///|
extern "C" fn wasmtime_se_first_dependency(
  handle : @c.Pointer[Unit],
  reference : UInt32,
) -> UInt64 = "moonfmi_wasmtime_se_first_dependency"

///|
pub fn WasmSeComponent::first_dependency(
  self : WasmSeComponent,
  reference : UInt32,
) -> (UInt64, UInt32, Int32) {
  let count = wasmtime_se_first_dependency(self.handle, reference)
  (
    count,
    wasmtime_se_last_value(self.handle),
    wasmtime_se_last_qualifier(self.handle),
  )
}
