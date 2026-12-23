///|
/// Adapts an LS-WASM scheduled-execution component to `@fmi.SeInstance`.
pub struct WasmSeInstance {
  component : WasmSeComponent
  mut start : Double
  mut stop : Double
}

///|
pub fn WasmSeInstance::new(component : WasmSeComponent) -> WasmSeInstance {
  { component, start: 0.0, stop: 1.0, }
}

///|
fn WasmSeInstance::sim_error(
  operation : String,
  error : WasmtimeError,
) -> @fmi.SimulationError {
  match error {
    WasmtimeError(message~) =>
      @fmi.SimulationError::FmiCall(operation~, detail=message)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn setup_experiment(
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
impl @fmi.SeInstance for WasmSeInstance with fn initialize(self) raise @fmi.SimulationError {
  self.component.initialize(self.start, self.stop) catch {
    error => raise WasmSeInstance::sim_error("initialize", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn activate_partition(
  self,
  clock_reference,
  activation_time,
) raise @fmi.SimulationError {
  self.component.activate(clock_reference, activation_time) catch {
    error => raise WasmSeInstance::sim_error("activate-model-partition", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn set_clock(
  self,
  reference,
  active,
) raise @fmi.SimulationError {
  self.component.set_clock(reference, active) catch {
    error => raise WasmSeInstance::sim_error("set-clock", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn get_clock(self, reference) raise @fmi.SimulationError {
  self.component.get_clock(reference) catch {
    error => raise WasmSeInstance::sim_error("get-clock", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn get_interval(self, reference) raise @fmi.SimulationError {
  self.component.interval(reference) catch {
    error => raise WasmSeInstance::sim_error("get-interval-decimal", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn read_real(self, value_reference) raise @fmi.SimulationError {
  self.component.get_real(value_reference) catch {
    error => raise WasmSeInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn write_real(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_real(value_reference, value) catch {
    error => raise WasmSeInstance::sim_error("set-float64", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn read_real_values(
  self,
  value_reference,
  n_values,
) -> Array[Double] raise @fmi.SimulationError {
  if n_values <= 0 {
    return []
  }
  self.component.get_float64_values([value_reference], n_values=Some(n_values)) catch {
    error => raise WasmSeInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.SeInstance for WasmSeInstance with fn finish(self) raise @fmi.SimulationError {
  self.component.terminate() catch {
    error => raise WasmSeInstance::sim_error("terminate", error)
  }
  self.component.close()
}

///|
/// Upcast for callers that only need the trait object.
pub fn WasmSeInstance::as_se(self : WasmSeInstance) -> &@fmi.SeInstance {
  self
}

///|
/// The full scheduled-execution driver behind this adapter: typed batch
/// channels, event/configuration modes, FMU state, dependency and derivative
/// queries. The instance owns the lifecycle, so drive the component through
/// this handle and let `finish`/`close` run on the instance.
pub fn WasmSeInstance::component(self : WasmSeInstance) -> WasmSeComponent {
  self.component
}
