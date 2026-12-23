// LS-WASM guest: minimal co-simulation instance (Adder: y = u1 + u2).
//
// Implements the trimmed LS-WASM subset from `wit/lswasm.wit`. Value
// references match the Adder model description: u1 = 0, u2 = 1, y = 2.
// Logging goes through the imported `callbacks.log-message`, never stdout.
//
// Canonical ABI: an exported constructor returns a resource handle, while
// exported methods receive the resource *rep*. The guest therefore keys its
// state table by the rep, and only the constructor ever sees the handle.

///|
priv struct CsState {
  mut u1 : Double
  mut u2 : Double
  mut y : Double
  mut time : Double
  mut terminated : Bool
  mut i32v : Int
  mut boolv : Bool
  mut stringv : String
  mut binaryv : FixedArray[Byte]
  mut f32v : Float
  mut clockv : Bool
  mut shiftv : Double
  mut shift_counter : UInt64
  mut shift_resolution : UInt64
  mut interval_counter : UInt64
  mut interval_resolution : UInt64
  mut last_derivative : Double
  mut intervalv : Double
  mut smi : Int
  mut si : Int64
  mut u8v : Byte
  mut umi : UInt
  mut u32v : UInt
  mut ui : UInt64
  arrayv : FixedArray[Double]
}

///|
let states : Array[CsState] = []

///|
fn state_of(instance : CoSimulationInstance) -> CsState {
  let CoSimulationInstance(rep) = instance
  states[rep]
}


///|
pub fn CoSimulationInstance::instantiate_co_simulation(
  instance_name : String,
  instantiation_token : String,
  resource_path : String,
  visible : Bool,
  logging_on : Bool,
  event_mode_used : Bool,
  early_return_allowed : Bool,
  required_intermediate_variables : Array[UInt],
) -> CoSimulationInstance? {
  ignore(instantiation_token)
  ignore(resource_path)
  ignore(visible)
  ignore(event_mode_used)
  ignore(early_return_allowed)
  let rep = states.length()
  states.push({ u1: 0.0, u2: 0.0, y: 0.0, time: 0.0, terminated: false, i32v: 0, boolv: false, stringv: "", binaryv: [], f32v: 0.0, clockv: false, intervalv: 0.25, shift_counter: 0UL, interval_counter: 0UL, interval_resolution: 1UL, last_derivative: 0.0, shift_resolution: 1UL, shiftv: 0.0, smi: 0, si: 0L, u8v: 0, umi: 0U, u32v: 0U, ui: 0UL, arrayv: FixedArray::make(3, 0.0) })
  if logging_on {
    @callbacks.log_message(
      instance_name,
      @types.Status::OK,
      "logEvents",
      "LS-WASM Adder: instantiated",
    )
  }
  Some(CoSimulationInstance::new(rep))
}

///|
pub fn CoSimulationInstance::enter_initialization_mode(
  self : CoSimulationInstance,
  tolerance : Double?,
  start_time : Double,
  stop_time : Double?,
) -> @types.Status {
  ignore(tolerance)
  ignore(stop_time)
  state_of(self).time = start_time
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::exit_initialization_mode(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::set_float64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  let mut position = 0
  for reference in value_references {
    match reference {
      0 => {
        if position >= values.length() {
          return @types.Status::ERROR
        }
        state.u1 = values[position]
        position += 1
      }
      1 => {
        if position >= values.length() {
          return @types.Status::ERROR
        }
        state.u2 = values[position]
        position += 1
      }
      40 =>
        for index = 0; index < 3 && position < values.length(); index = index + 1 {
          state.arrayv[index] = values[position]
          position += 1
        }
      _ => return @types.Status::ERROR
    }
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_float64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : Array[Double] = []
  for reference in value_references {
    match reference {
      0 => values.push(state.u1)
      1 => values.push(state.u2)
      2 => values.push(state.y)
      40 =>
        for index = 0; index < 3; index = index + 1 {
          values.push(state.arrayv[index])
        }
      _ => return Err(@types.Status::ERROR)
    }
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn CoSimulationInstance::do_step(
  self : CoSimulationInstance,
  current_communication_point : Double,
  communication_step_size : Double,
  no_set_fmu_state_prior_to_current_point : Bool,
) -> Result[DoStepResult, @types.Status] {
  ignore(no_set_fmu_state_prior_to_current_point)
  let state = state_of(self)
  if state.terminated {
    return Err(@types.Status::ERROR)
  }
  state.time = current_communication_point + communication_step_size
  state.y = state.u1 + state.u2
  @callbacks.lock_preemption()
  let _ = @iuc.intermediate_update(state.time, false, true, true, true)
  @callbacks.unlock_preemption()
  @callbacks.clock_update()
  Ok({
    last_successful_time: state.time,
    event_handling_needed: false,
    terminate_simulation: false,
    early_return: false,
  })
}

///|
pub fn CoSimulationInstance::terminate(
  self : CoSimulationInstance,
) -> @types.Status {
  state_of(self).terminated = true
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::dtor(self : CoSimulationInstance) -> Unit {
  ignore(self)
}

///|
pub fn CoSimulationInstance::get_fmu_state(
  self : CoSimulationInstance,
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let text = "\{state.u1};\{state.u2};\{state.y};\{state.time}"
  let bytes = @utf8.encode(text)
  Ok(FixedArray::from_iter(bytes.iter()))
}

///|
pub fn CoSimulationInstance::set_fmu_state(
  self : CoSimulationInstance,
  state : FixedArray[Byte],
) -> @types.Status {
  let text = @utf8.decode_lossy(Bytes::from_iter(state.iter()).exact_view())
  let parts = text.split(";").to_array()
  if parts.length() != 4 {
    return @types.Status::ERROR
  }
  let target = state_of(self)
  target.u1 = @string.parse_double(parts[0].to_owned()) catch { _ => return @types.Status::ERROR }
  target.u2 = @string.parse_double(parts[1].to_owned()) catch { _ => return @types.Status::ERROR }
  target.y = @string.parse_double(parts[2].to_owned()) catch { _ => return @types.Status::ERROR }
  target.time = @string.parse_double(parts[3].to_owned()) catch { _ => return @types.Status::ERROR }
  @types.Status::OK
}
///|
pub fn CoSimulationInstance::set_int32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 3 {
      return @types.Status::ERROR
    }
    state.i32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_int32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Int] = FixedArray::make(
    value_references.length(),
    0,
  )
  for index, reference in value_references {
    if reference != 3 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.i32v
  }
  Ok(values)
}
///|
pub fn CoSimulationInstance::set_boolean(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 4 {
      return @types.Status::ERROR
    }
    state.boolv = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_boolean(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    if reference != 4 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.boolv)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_string(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[String],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 5 {
      return @types.Status::ERROR
    }
    state.stringv = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_string(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[String], @types.Status] {
  let state = state_of(self)
  let values : Array[String] = []
  for reference in value_references {
    if reference != 5 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.stringv)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_binary(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[FixedArray[Byte]],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 6 {
      return @types.Status::ERROR
    }
    state.binaryv = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_binary(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[FixedArray[Byte]], @types.Status] {
  let state = state_of(self)
  let values : Array[FixedArray[Byte]] = []
  for reference in value_references {
    if reference != 6 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.binaryv)
  }
  Ok(values)
}


///|
pub fn CoSimulationInstance::enter_event_mode(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::enter_step_mode(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::update_discrete_states(
  self : CoSimulationInstance,
) -> Result[@types.DiscreteStatesInfo, @types.Status] {
  ignore(self)
  Ok({
    new_discrete_states_needed: false,
    terminate_simulation: false,
    nominals_of_continuous_states_changed: false,
    values_of_continuous_states_changed: false,
    next_event_time_defined: false,
    next_event_time: 0.0,
  })
}

///|
pub fn CoSimulationInstance::evaluate_discrete_states(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::reset(self : CoSimulationInstance) -> @types.Status {
  let state = state_of(self)
  state.u1 = 0.0
  state.u2 = 0.0
  state.y = 0.0
  state.time = 0.0
  state.terminated = false
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::set_debug_logging(
  self : CoSimulationInstance,
  logging_on : Bool,
  categories : Array[String],
) -> @types.Status {
  ignore(self)
  ignore(logging_on)
  for category in categories {
    if category.length() == 0 {
      return @types.Status::ERROR
    }
  }
  @types.Status::OK
}


///|
pub fn CoSimulationInstance::set_float32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[Float],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 7 {
      return @types.Status::ERROR
    }
    state.f32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_float32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Float], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Float] = FixedArray::make(
    value_references.length(),
    0.0,
  )
  for index, reference in value_references {
    if reference != 7 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.f32v
  }
  Ok(values)
}

///|

///|
pub fn CoSimulationInstance::set_int8(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 3 {
      return @types.Status::ERROR
    }
    state.smi = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_int8(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for index, reference in value_references {
    if reference != 3 {
      return Err(@types.Status::ERROR)
    }
    
values.push(state.smi)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_int16(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 8 {
      return @types.Status::ERROR
    }
    state.smi = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_int16(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for index, reference in value_references {
    if reference != 8 {
      return Err(@types.Status::ERROR)
    }
    
values.push(state.smi)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_int64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[Int64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 9 {
      return @types.Status::ERROR
    }
    state.si = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_int64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int64], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Int64] = FixedArray::make(value_references.length(), 0L)
  for index, reference in value_references {
    if reference != 9 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.si
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_uint8(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[Byte],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 10 {
      return @types.Status::ERROR
    }
    state.u8v = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_uint8(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Byte] = FixedArray::make(value_references.length(), 0)
  for index, reference in value_references {
    if reference != 10 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.u8v
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_uint16(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 11 {
      return @types.Status::ERROR
    }
    state.umi = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_uint16(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[UInt], @types.Status] {
  let state = state_of(self)
  let values : Array[UInt] = []
  for index, reference in value_references {
    if reference != 11 {
      return Err(@types.Status::ERROR)
    }
    
values.push(state.umi)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_uint32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 12 {
      return @types.Status::ERROR
    }
    state.u32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_uint32(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[UInt] = FixedArray::make(value_references.length(), 0U)
  for index, reference in value_references {
    if reference != 12 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.u32v
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_uint64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 13 {
      return @types.Status::ERROR
    }
    state.ui = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_uint64(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt64], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[UInt64] = FixedArray::make(value_references.length(), 0UL)
  for index, reference in value_references {
    if reference != 13 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.ui
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::get_number_of_variable_dependencies(
  self : CoSimulationInstance,
  vr : UInt,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  ignore(vr)
  Ok(1UL)
}

///|
pub fn CoSimulationInstance::get_variable_dependencies(
  self : CoSimulationInstance,
  dependent : UInt,
) -> Result[Array[@types.VariableDependency], @types.Status] {
  ignore(self)
  let entry : @types.VariableDependency = {
    dependent_value_reference: dependent,
    element_index_of_dependent: 0U,
    independent_value_reference: 1U,
    element_index_of_independent: 0U,
    kind: @types.DependencyKind::DEPENDENT,
  }
  Ok([entry])
}

///|
pub fn CoSimulationInstance::get_directional_derivative(
  self : CoSimulationInstance,
  unknowns : Array[UInt],
  knowns : Array[UInt],
  seed : FixedArray[Double],
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  ignore(unknowns)
  ignore(knowns)
  Ok(seed)
}

///|
pub fn CoSimulationInstance::get_adjoint_derivative(
  self : CoSimulationInstance,
  unknowns : Array[UInt],
  knowns : Array[UInt],
  seed : FixedArray[Double],
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  ignore(unknowns)
  ignore(knowns)
  Ok(seed)
}

///|
pub fn CoSimulationInstance::enter_configuration_mode(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::exit_configuration_mode(
  self : CoSimulationInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::set_clock(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 14 {
      return @types.Status::ERROR
    }
    state.clockv = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_clock(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    if reference != 14 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.clockv)
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_interval_decimal(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  intervals : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 14 {
      return @types.Status::ERROR
    }
    state.intervalv = intervals[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_interval_decimal(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[(Double, @types.IntervalQualifier)], @types.Status] {
  let state = state_of(self)
  let values : Array[(Double, @types.IntervalQualifier)] = []
  for reference in value_references {
    if reference != 14 {
      return Err(@types.Status::ERROR)
    }
    values.push((state.intervalv, @types.IntervalQualifier::INTERVAL_UNCHANGED))
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_shift_decimal(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  shifts : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 14 {
      return @types.Status::ERROR
    }
    state.shiftv = shifts[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_shift_decimal(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Double] = FixedArray::make(
    value_references.length(),
    0.0,
  )
  for index, reference in value_references {
    if reference != 14 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.shiftv
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::get_shift_fraction(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[@types.IntervalFraction], @types.Status] {
  ignore(self)
  ignore(value_references)
  let state = state_of(self)
  let values : Array[@types.IntervalFraction] = []
  for reference in value_references {
    if reference != 14 {
      return Err(@types.Status::ERROR)
    }
    values.push({ counter: state.shift_counter, resolution: state.shift_resolution })
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_shift_fraction(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  shifts : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 14 {
      return @types.Status::ERROR
    }
    state.shift_counter = shifts[index].counter
    state.shift_resolution = shifts[index].resolution
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::set_interval_fraction(
  self : CoSimulationInstance,
  value_references : Array[UInt],
  intervals : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 14 {
      return @types.Status::ERROR
    }
    state.interval_counter = intervals[index].counter
    state.interval_resolution = intervals[index].resolution
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_interval_fraction(
  self : CoSimulationInstance,
  value_references : Array[UInt],
) -> Result[Array[(@types.IntervalFraction, @types.IntervalQualifier)], @types.Status] {
  let state = state_of(self)
  let values : Array[(@types.IntervalFraction, @types.IntervalQualifier)] = []
  for reference in value_references {
    if reference != 14 {
      return Err(@types.Status::ERROR)
    }
    values.push(({ counter: state.interval_counter, resolution: state.interval_resolution }, @types.IntervalQualifier::INTERVAL_UNCHANGED))
  }
  Ok(values)
}

///|
pub fn CoSimulationInstance::set_input_derivatives(
  self : CoSimulationInstance,
  requests : Array[(UInt, UInt)],
  values : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, _request in requests {
    state.last_derivative = values[index]
  }
  @types.Status::OK
}

///|
pub fn CoSimulationInstance::get_output_derivatives(
  self : CoSimulationInstance,
  requests : Array[(UInt, UInt)],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Double] = FixedArray::make(requests.length(), 0.0)
  for index, _request in requests {
    values[index] = state.last_derivative
  }
  Ok(values)
}
