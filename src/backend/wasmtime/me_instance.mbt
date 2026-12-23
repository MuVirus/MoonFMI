///|
/// Adapts an LS-WASM model-exchange component to `@fmi.MeInstance`.
pub struct WasmMeInstance {
  component : WasmMeComponent
  mut start : Double
  mut stop : Double
}

///|
pub fn WasmMeInstance::new(component : WasmMeComponent) -> WasmMeInstance {
  { component, start: 0.0, stop: 1.0, }
}

///|
fn WasmMeInstance::sim_error(
  operation : String,
  error : WasmtimeError,
) -> @fmi.SimulationError {
  match error {
    WasmtimeError(message~) =>
      @fmi.SimulationError::FmiCall(operation~, detail=message)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn setup_experiment(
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
impl @fmi.MeInstance for WasmMeInstance with fn initialize(self) raise @fmi.SimulationError {
  self.component.initialize(self.start, self.stop) catch {
    error => raise WasmMeInstance::sim_error("initialize", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn set_time(self, time) raise @fmi.SimulationError {
  self.component.set_time(time) catch {
    error => raise WasmMeInstance::sim_error("set-time", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn set_continuous_states(
  self,
  states,
) raise @fmi.SimulationError {
  for index, value in states {
    self.component.set_state(index, value) catch {
      error => raise WasmMeInstance::sim_error("set-continuous-states", error)
    }
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn get_continuous_states(
  self,
  states,
) raise @fmi.SimulationError {
  for index = 0; index < states.length(); index = index + 1 {
    let value = self.component.get_state(index) catch {
      error => raise WasmMeInstance::sim_error("get-continuous-states", error)
    }
    states[index] = value
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn get_derivatives(
  self,
  derivatives,
) raise @fmi.SimulationError {
  for index = 0; index < derivatives.length(); index = index + 1 {
    let value = self.component.get_derivative(index) catch {
      error =>
        raise WasmMeInstance::sim_error(
          "get-continuous-state-derivatives", error,
        )
    }
    derivatives[index] = value
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn get_event_indicators(
  self,
  indicators,
) raise @fmi.SimulationError {
  for index = 0; index < indicators.length(); index = index + 1 {
    let value = self.component.get_indicator(index) catch {
      error => raise WasmMeInstance::sim_error("get-event-indicators", error)
    }
    indicators[index] = value
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn get_nominals_of_continuous_states(
  self,
  nominals,
) raise @fmi.SimulationError {
  for index = 0; index < nominals.length(); index = index + 1 {
    let value = self.component.get_nominal(index) catch {
      error =>
        raise WasmMeInstance::sim_error(
          "get-nominals-of-continuous-states", error,
        )
    }
    nominals[index] = value
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn enter_event_mode(self) raise @fmi.SimulationError {
  self.component.enter_event_mode() catch {
    error => raise WasmMeInstance::sim_error("enter-event-mode", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn new_discrete_states(self) raise @fmi.SimulationError {
  self.component.update_discrete_states() catch {
    error => raise WasmMeInstance::sim_error("update-discrete-states", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn enter_continuous_time_mode(self) raise @fmi.SimulationError {
  self.component.enter_continuous_time_mode() catch {
    error =>
      raise WasmMeInstance::sim_error("enter-continuous-time-mode", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn completed_integrator_step(
  self,
  no_set_fmu_state_prior~,
) raise @fmi.SimulationError {
  self.component.completed_step(no_set_fmu_state_prior) catch {
    error => raise WasmMeInstance::sim_error("completed-integrator-step", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn read_real(self, value_reference) raise @fmi.SimulationError {
  self.component.get_real(value_reference) catch {
    error => raise WasmMeInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn write_real(
  self,
  value_reference,
  value,
) raise @fmi.SimulationError {
  self.component.set_real(value_reference, value) catch {
    error => raise WasmMeInstance::sim_error("set-float64", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn read_real_values(
  self,
  value_reference,
  n_values,
) -> Array[Double] raise @fmi.SimulationError {
  if n_values <= 0 {
    return []
  }
  self.component.get_float64_values([value_reference], n_values=Some(n_values)) catch {
    error => raise WasmMeInstance::sim_error("get-float64", error)
  }
}

///|
impl @fmi.MeInstance for WasmMeInstance with fn finish(self) raise @fmi.SimulationError {
  self.component.terminate() catch {
    error => raise WasmMeInstance::sim_error("terminate", error)
  }
  self.component.close()
}

///|
/// Upcast for callers that only need the trait object.
pub fn WasmMeInstance::as_me(self : WasmMeInstance) -> &@fmi.MeInstance {
  self
}

///|
/// The full model-exchange driver behind this adapter: typed batch channels,
/// clock activation, event/configuration modes, FMU state, dependency and
/// derivative queries. The instance owns the lifecycle, so drive the
/// component through this handle and let `finish`/`close` run on the instance.
pub fn WasmMeInstance::component(self : WasmMeInstance) -> WasmMeComponent {
  self.component
}
