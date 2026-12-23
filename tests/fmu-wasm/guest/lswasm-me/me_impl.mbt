// LS-WASM model-exchange guest: Dahlquist x' = -x, x(0) = 1.
//
// Value references: x = 0 (continuous state), dx = 1 (derivative), y = 2
// (output, equals x). One continuous state, no event indicators.

///|
priv struct MeState {
  mut x : Double
  mut time : Double
  mut i32v : Int
  mut terminated : Bool
  mut boolv : Bool
  mut stringv : String
  mut binaryv : FixedArray[Byte]
  mut smi : Int
  mut si : Int64
  mut u8v : Byte
  mut umi : UInt
  mut u32v : UInt
  mut ui : UInt64
  mut f32v : Float
  mut shiftv : Double
  mut shift_counter : UInt64
  mut shift_resolution : UInt64
  mut interval_counter : UInt64
  mut interval_resolution : UInt64
  mut intervalv : Double
  mut clock_active : Bool
  arrayv : FixedArray[Double]
}

///|
let states : Array[MeState] = []

///|
fn state_of(instance : ModelExchangeInstance) -> MeState {
  let ModelExchangeInstance(rep) = instance
  states[rep]
}

///|
pub fn ModelExchangeInstance::instantiate_model_exchange(
  instance_name : String,
  instantiation_token : String,
  resource_path : String,
  visible : Bool,
  logging_on : Bool,
) -> ModelExchangeInstance? {
  ignore(instantiation_token)
  ignore(resource_path)
  ignore(visible)
  let rep = states.length()
  states.push({ x: 1.0, time: 0.0, terminated: false, i32v: 0, boolv: false, stringv: "", binaryv: [], smi: 0, si: 0L, u8v: 0, umi: 0U, u32v: 0U, ui: 0UL, f32v: 0.0, shiftv: 0.0, intervalv: 0.25, shift_counter: 0UL, shift_resolution: 1UL, interval_counter: 0UL, interval_resolution: 1UL, clock_active: false, arrayv: FixedArray::make(3, 0.0) })
  if logging_on {
    @callbacks.log_message(
      instance_name,
      @types.Status::OK,
      "logEvents",
      "LS-WASM Dahlquist ME: instantiated",
    )
  }
  Some(ModelExchangeInstance::new(rep))
}

///|
pub fn ModelExchangeInstance::enter_initialization_mode(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::exit_initialization_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::enter_continuous_time_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::enter_event_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::update_discrete_states(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::set_time(
  self : ModelExchangeInstance,
  time : Double,
) -> @types.Status {
  state_of(self).time = time
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::set_continuous_states(
  self : ModelExchangeInstance,
  continuous_states : FixedArray[Double],
) -> @types.Status {
  if continuous_states.length() != 1 {
    return @types.Status::ERROR
  }
  state_of(self).x = continuous_states[0]
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_continuous_states(
  self : ModelExchangeInstance,
) -> Result[FixedArray[Double], @types.Status] {
  Ok([state_of(self).x])
}

///|
pub fn ModelExchangeInstance::get_continuous_state_derivatives(
  self : ModelExchangeInstance,
) -> Result[FixedArray[Double], @types.Status] {
  Ok([-state_of(self).x])
}

///|
pub fn ModelExchangeInstance::get_event_indicators(
  self : ModelExchangeInstance,
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  Ok([])
}

///|
pub fn ModelExchangeInstance::get_nominals_of_continuous_states(
  self : ModelExchangeInstance,
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  Ok([1.0])
}

///|
pub fn ModelExchangeInstance::completed_integrator_step(
  self : ModelExchangeInstance,
  no_set_fmu_state_prior_to_current_point : Bool,
) -> Result[CompletedStepResult, @types.Status] {
  ignore(self)
  ignore(no_set_fmu_state_prior_to_current_point)
  @callbacks.lock_preemption()
  @callbacks.unlock_preemption()
  @callbacks.clock_update()
  Ok({ enter_event_mode: false, terminate_simulation: false })
}

///|
pub fn ModelExchangeInstance::set_float64(
  self : ModelExchangeInstance,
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
        state.x = values[position]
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
pub fn ModelExchangeInstance::get_float64(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : Array[Double] = []
  for reference in value_references {
    match reference {
      0 => values.push(state.x)
      1 => values.push(-state.x)
      2 => values.push(state.x)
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
pub fn ModelExchangeInstance::terminate(
  self : ModelExchangeInstance,
) -> @types.Status {
  state_of(self).terminated = true
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::dtor(self : ModelExchangeInstance) -> Unit {
  ignore(self)
}

///|
pub fn ModelExchangeInstance::set_int32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 20 {
      return @types.Status::ERROR
    }
    state.i32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_int32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Int] = FixedArray::make(value_references.length(), 0)
  for index, reference in value_references {
    if reference != 20 {
      return Err(@types.Status::ERROR)
    }
    values[index] = state.i32v
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::set_debug_logging(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::reset(
  self : ModelExchangeInstance,
) -> @types.Status {
  let state = state_of(self)
  state.x = 1.0
  state.time = 0.0
  state.terminated = false
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::enter_configuration_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::exit_configuration_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::enter_step_mode(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::evaluate_discrete_states(
  self : ModelExchangeInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}


///|
pub fn ModelExchangeInstance::set_boolean(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 21 {
      return @types.Status::ERROR
    }
    state.boolv = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_boolean(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    if reference != 21 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.boolv)
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::set_string(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[String],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 22 {
      return @types.Status::ERROR
    }
    state.stringv = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_string(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[String], @types.Status] {
  let state = state_of(self)
  let values : Array[String] = []
  for reference in value_references {
    if reference != 22 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.stringv)
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_binary(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[FixedArray[Byte]],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 23 {
      return @types.Status::ERROR
    }
    state.binaryv = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_binary(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[FixedArray[Byte]], @types.Status] {
  let state = state_of(self)
  let values : Array[FixedArray[Byte]] = []
  for reference in value_references {
    if reference != 23 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.binaryv)
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::set_int8(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 24 {
      return @types.Status::ERROR
    }
    state.smi = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_int8(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for _reference in value_references {
    values.push(state.smi)
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::set_int16(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 25 {
      return @types.Status::ERROR
    }
    state.smi = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_int16(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for _reference in value_references {
    values.push(state.smi)
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_int64(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[Int64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 26 {
      return @types.Status::ERROR
    }
    state.si = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_int64(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int64], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Int64] = FixedArray::make(value_references.length(), 0L)
  for index, _reference in value_references {
    values[index] = state.si
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_uint8(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[Byte],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 27 {
      return @types.Status::ERROR
    }
    state.u8v = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_uint8(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Byte] = FixedArray::make(value_references.length(), 0)
  for index, _reference in value_references {
    values[index] = state.u8v
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_uint16(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 28 {
      return @types.Status::ERROR
    }
    state.umi = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_uint16(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[UInt], @types.Status] {
  let state = state_of(self)
  let values : Array[UInt] = []
  for _reference in value_references {
    values.push(state.umi)
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_uint32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 29 {
      return @types.Status::ERROR
    }
    state.u32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_uint32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[UInt] = FixedArray::make(value_references.length(), 0U)
  for index, _reference in value_references {
    values[index] = state.u32v
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_uint64(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 30 {
      return @types.Status::ERROR
    }
    state.ui = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_uint64(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt64], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[UInt64] = FixedArray::make(value_references.length(), 0UL)
  for index, _reference in value_references {
    values[index] = state.ui
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_float32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : FixedArray[Float],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 31 {
      return @types.Status::ERROR
    }
    state.f32v = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_float32(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Float], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Float] = FixedArray::make(value_references.length(), 0.0)
  for index, _reference in value_references {
    values[index] = state.f32v
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::get_number_of_variable_dependencies(
  self : ModelExchangeInstance,
  vr : UInt,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  ignore(vr)
  Ok(1UL)
}

///|
pub fn ModelExchangeInstance::get_directional_derivative(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::get_adjoint_derivative(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::get_number_of_continuous_states(
  self : ModelExchangeInstance,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  Ok(1UL)
}

///|
pub fn ModelExchangeInstance::get_number_of_event_indicators(
  self : ModelExchangeInstance,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  Ok(0UL)
}

///|
pub fn ModelExchangeInstance::get_output_derivatives(
  self : ModelExchangeInstance,
  requests : Array[(UInt, UInt)],
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  let values : FixedArray[Double] = FixedArray::make(requests.length(), 0.5)
  Ok(values)
}

///|
pub fn ModelExchangeInstance::get_fmu_state(
  self : ModelExchangeInstance,
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let text = "\{state.x};\{state.time}"
  let bytes = @utf8.encode(text)
  Ok(FixedArray::from_iter(bytes.iter()))
}

///|
pub fn ModelExchangeInstance::set_fmu_state(
  self : ModelExchangeInstance,
  state : FixedArray[Byte],
) -> @types.Status {
  let text = @utf8.decode_lossy(Bytes::from_iter(state.iter()).exact_view())
  let parts = text.split(";").to_array()
  if parts.length() != 2 {
    return @types.Status::ERROR
  }
  let target = state_of(self)
  target.x = @string.parse_double(parts[0].to_owned()) catch {
    _ => return @types.Status::ERROR
  }
  target.time = @string.parse_double(parts[1].to_owned()) catch {
    _ => return @types.Status::ERROR
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::set_shift_decimal(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  shifts : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 31 {
      return @types.Status::ERROR
    }
    state.shiftv = shifts[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_shift_decimal(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : FixedArray[Double] = FixedArray::make(value_references.length(), 0.0)
  for index, _reference in value_references {
    values[index] = state.shiftv
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_interval_decimal(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  intervals : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 31 {
      return @types.Status::ERROR
    }
    state.intervalv = intervals[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_interval_decimal(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[(Double, @types.IntervalQualifier)], @types.Status] {
  let state = state_of(self)
  let values : Array[(Double, @types.IntervalQualifier)] = []
  for reference in value_references {
    if reference != 31 {
      return Err(@types.Status::ERROR)
    }
    values.push((state.intervalv, @types.IntervalQualifier::INTERVAL_UNCHANGED))
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_shift_fraction(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  shifts : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 31 {
      return @types.Status::ERROR
    }
    state.shift_counter = shifts[index].counter
    state.shift_resolution = shifts[index].resolution
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_shift_fraction(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[@types.IntervalFraction], @types.Status] {
  let state = state_of(self)
  let values : Array[@types.IntervalFraction] = []
  for reference in value_references {
    if reference != 31 {
      return Err(@types.Status::ERROR)
    }
    values.push({ counter: state.shift_counter, resolution: state.shift_resolution })
  }
  Ok(values)
}

///|
pub fn ModelExchangeInstance::set_interval_fraction(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  intervals : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 31 {
      return @types.Status::ERROR
    }
    state.interval_counter = intervals[index].counter
    state.interval_resolution = intervals[index].resolution
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_interval_fraction(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[(@types.IntervalFraction, @types.IntervalQualifier)], @types.Status] {
  let state = state_of(self)
  let values : Array[(@types.IntervalFraction, @types.IntervalQualifier)] = []
  for reference in value_references {
    if reference != 31 {
      return Err(@types.Status::ERROR)
    }
    values.push(({ counter: state.interval_counter, resolution: state.interval_resolution }, @types.IntervalQualifier::INTERVAL_UNCHANGED))
  }
  Ok(values)
}


///|
pub fn ModelExchangeInstance::get_variable_dependencies(
  self : ModelExchangeInstance,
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
pub fn ModelExchangeInstance::set_clock(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 32U || index >= values.length() {
      return @types.Status::ERROR
    }
    state.clock_active = values[index]
  }
  @types.Status::OK
}

///|
pub fn ModelExchangeInstance::get_clock(
  self : ModelExchangeInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    if reference != 32U {
      return Err(@types.Status::ERROR)
    }
    values.push(state.clock_active)
  }
  Ok(values)
}
