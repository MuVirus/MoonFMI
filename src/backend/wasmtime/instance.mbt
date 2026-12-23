///|
/// Adapts an LS-WASM component to the `CsInstance` surface the master
/// algorithm drives (`src/sim/cs.mbt`).
pub struct WasmCsInstance {
  component : WasmComponent
  mut start : Double
  mut stop : Double
  mut saved_state : Bytes?
}

///|
pub fn WasmCsInstance::new(component : WasmComponent) -> WasmCsInstance {
  { component, start: 0.0, stop: 1.0, saved_state: None, }
}

///|
fn WasmCsInstance::sim_error(
  operation : String,
  error : WasmtimeError,
) -> @fmi.SimulationError {
  match error {
    WasmtimeError(message~) =>
      @fmi.SimulationError::FmiCall(operation~, detail=message)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn setup_experiment(
  self,
  start~,
  stop~,
) raise @fmi.SimulationError {
  self.start = start
  match stop {
    Some(value) => self.stop = value
    None => ()
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn initialize(self) raise @fmi.SimulationError {
  self.component.enter_initialization(self.start, self.stop) catch {
    error => raise WasmCsInstance::sim_error("enter-initialization-mode", error)
  }
  self.component.exit_initialization() catch {
    error => raise WasmCsInstance::sim_error("exit-initialization-mode", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn step(self, t, h) raise @fmi.SimulationError {
  self.component.do_step(t, h) catch {
    error => raise WasmCsInstance::sim_error("do-step", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_real(self, value_reference) raise @fmi.SimulationError {
  self.component.get_real(value_reference) catch {
    error => raise WasmCsInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn write_real(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_real(value_reference, value) catch {
    error => raise WasmCsInstance::sim_error("set-float64", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_real_values(
  self,
  value_reference,
  n_values,
) -> Array[Double] raise @fmi.SimulationError {
  if n_values <= 0 {
    return []
  }
  self.component.get_float64_values([value_reference], n_values=Some(n_values)) catch {
    error => raise WasmCsInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_integer(
  self,
  value_reference,
) raise @fmi.SimulationError {
  self.component.get_integer(value_reference) catch {
    error => raise WasmCsInstance::sim_error("get-int32", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn write_integer(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_integer(value_reference, value) catch {
    error => raise WasmCsInstance::sim_error("set-int32", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_boolean(
  self,
  value_reference,
) raise @fmi.SimulationError {
  self.component.get_boolean(value_reference) catch {
    error => raise WasmCsInstance::sim_error("get-boolean", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn write_boolean(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_boolean(value_reference, value) catch {
    error => raise WasmCsInstance::sim_error("set-boolean", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_string(
  self,
  value_reference,
) raise @fmi.SimulationError {
  self.component.get_string(value_reference) catch {
    error => raise WasmCsInstance::sim_error("get-string", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn write_string(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_string(value_reference, value) catch {
    error => raise WasmCsInstance::sim_error("set-string", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn read_binary(
  self,
  value_reference,
) raise @fmi.SimulationError {
  self.component.get_binary(value_reference) catch {
    error => raise WasmCsInstance::sim_error("get-binary", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn write_binary(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_binary(value_reference, value) catch {
    error => raise WasmCsInstance::sim_error("set-binary", error)
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn supports_state_capture(self) -> Bool {
  let _ = self
  true
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn begin_rollback_point(self) raise @fmi.SimulationError {
  self.saved_state = Some(
    self.component.save_state() catch {
      error => raise WasmCsInstance::sim_error("get-fmu-state", error)
    },
  )
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn rollback(self) raise @fmi.SimulationError {
  match self.saved_state {
    Some(state) =>
      self.component.restore_state(state) catch {
        error => raise WasmCsInstance::sim_error("set-fmu-state", error)
      }
    None =>
      raise @fmi.SimulationError::Config(
        detail="no rollback point was captured",
      )
  }
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn commit_rollback_point(self) raise @fmi.SimulationError {
  self.saved_state = None
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn intermediate_update_count(self) -> Int64 raise @fmi.SimulationError {
  self.component.intermediate_update_count()
}

///|
impl @fmi.CsInstance for WasmCsInstance with fn finish(self) raise @fmi.SimulationError {
  self.component.terminate() catch {
    error => raise WasmCsInstance::sim_error("terminate", error)
  }
  self.component.close()
}

///|
/// Upcast for callers that only need the trait object.
pub fn WasmCsInstance::as_cs(self : WasmCsInstance) -> &@fmi.CsInstance {
  self
}

///|
/// The full co-simulation driver behind this adapter: typed batch channels,
/// clock activation, event/configuration modes, FMU state, dependency and
/// derivative queries. The instance owns the lifecycle, so drive the
/// component through this handle and let `finish`/`close` run on the instance.
pub fn WasmCsInstance::component(self : WasmCsInstance) -> WasmComponent {
  self.component
}
