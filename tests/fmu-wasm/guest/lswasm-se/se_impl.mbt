// LS-WASM scheduled-execution guest: one countdown clock, y counts ticks.
//
// Value references: clock = 0 (input clock, interval 0.1), y = 1 (output).

///|
priv struct SeState {
  mut y : Double
  mut time : Double
  mut active : Bool
  mut interval_pending : Bool
  mut boolv : Bool
  mut stringv : String
  mut binaryv : FixedArray[Byte]
  mut i8v : Int
  mut i16v : Int
  mut u8v : Int
  mut u16v : UInt
  mut i32v : Int
  mut i64v : Int64
  mut u32v : UInt
  mut u64v : UInt64
  mut f32v : Float
  mut interval : Double
  mut shift : Double
  mut interval_counter : Int
  mut shift_counter : Int
  mut terminated : Bool
  arrayv : FixedArray[Double]
}

///|
let states : Array[SeState] = []

///|
fn state_of(instance : ScheduledExecutionInstance) -> SeState {
  let ScheduledExecutionInstance(rep) = instance
  states[rep]
}

///|
pub fn ScheduledExecutionInstance::instantiate_scheduled_execution(
  instance_name : String,
  instantiation_token : String,
  resource_path : String,
  visible : Bool,
  logging_on : Bool,
) -> ScheduledExecutionInstance? {
  ignore(instantiation_token)
  ignore(resource_path)
  ignore(visible)
  let rep = states.length()
  states.push({ y: 0.0, time: 0.0, active: false, interval_pending: true, boolv: false, stringv: "", binaryv: [], i8v: 0, i16v: 0, u8v: 0, u16v: 0, i32v: 0, i64v: 0L, u32v: 0, u64v: 0UL, f32v: 0.0, interval: 0.1, shift: 0.0, interval_counter: 0, shift_counter: 0, terminated: false, arrayv: FixedArray::make(3, 0.0) })
  if logging_on {
    @callbacks.log_message(
      instance_name,
      @types.Status::OK,
      "logEvents",
      "LS-WASM Counter SE: instantiated",
    )
  }
  Some(ScheduledExecutionInstance::new(rep))
}

///|
pub fn ScheduledExecutionInstance::enter_initialization_mode(
  self : ScheduledExecutionInstance,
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
pub fn ScheduledExecutionInstance::exit_initialization_mode(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::set_clock(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference != 0 {
      return @types.Status::ERROR
    }
    state.active = values[index]
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_clock(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    if reference != 0 {
      return Err(@types.Status::ERROR)
    }
    values.push(state.active)
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::get_interval_decimal(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[(Double, @types.IntervalQualifier)], @types.Status] {
  let state = state_of(self)
  let values : Array[(Double, @types.IntervalQualifier)] = []
  for reference in value_references {
    if reference != 0 {
      return Err(@types.Status::ERROR)
    }
    let qualifier = if state.interval_pending {
      @types.IntervalQualifier::INTERVAL_CHANGED
    } else {
      @types.IntervalQualifier::INTERVAL_UNCHANGED
    }
    state.interval_pending = false
    values.push((state.interval, qualifier))
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::activate_model_partition(
  self : ScheduledExecutionInstance,
  clock_reference : UInt,
  activation_time : Double,
) -> @types.Status {
  if clock_reference != 0 {
    return @types.Status::ERROR
  }
  let state = state_of(self)
  @callbacks.lock_preemption()
  state.time = activation_time
  state.y = state.y + 1.0
  state.interval_pending = true
  @callbacks.unlock_preemption()
  @callbacks.clock_update()
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::set_float64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  let mut position = 0
  for reference in value_references {
    match reference {
      1 => {
        if position >= values.length() {
          return @types.Status::ERROR
        }
        state.y = values[position]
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
pub fn ScheduledExecutionInstance::get_float64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : Array[Double] = []
  for reference in value_references {
    match reference {
      1 => values.push(state.y)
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
pub fn ScheduledExecutionInstance::terminate(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  state_of(self).terminated = true
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::dtor(
  self : ScheduledExecutionInstance,
) -> Unit {
  ignore(self)
}

///|
pub fn ScheduledExecutionInstance::set_debug_logging(
  self : ScheduledExecutionInstance,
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
pub fn ScheduledExecutionInstance::reset(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  let state = state_of(self)
  state.y = 0.0
  state.time = 0.0
  state.terminated = false
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::enter_event_mode(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::update_discrete_states(
  self : ScheduledExecutionInstance,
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
pub fn ScheduledExecutionInstance::evaluate_discrete_states(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::enter_configuration_mode(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::exit_configuration_mode(
  self : ScheduledExecutionInstance,
) -> @types.Status {
  ignore(self)
  @types.Status::OK
}



///|
pub fn ScheduledExecutionInstance::set_shift_decimal(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  shifts : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 0 && index < shifts.length() {
      state.shift = shifts[index]
      state.shift_counter = state.shift_counter + 1
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_shift_decimal(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : Array[Double] = []
  for reference in value_references {
    values.push(if reference == 0 { state.shift } else { 0.0 })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_interval_decimal(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  intervals : FixedArray[Double],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 0 && index < intervals.length() {
      state.interval = intervals[index]
      state.interval_counter = state.interval_counter + 1
      state.interval_pending = true
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::set_shift_fraction(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  shifts : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 0 && index < shifts.length() {
      state.shift = shifts[index].counter.to_double() / shifts[index].resolution.to_double()
      state.shift_counter = state.shift_counter + 1
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_shift_fraction(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[@types.IntervalFraction], @types.Status] {
  let state = state_of(self)
  let values : Array[@types.IntervalFraction] = []
  for reference in value_references {
    values.push(
      if reference == 0 {
        {
          counter: (state.shift * 1000.0).to_int64().reinterpret_as_uint64(),
          resolution: 1000UL,
        }
      } else {
        { counter: 0UL, resolution: 1UL }
      },
    )
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_interval_fraction(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  intervals : Array[@types.IntervalFraction],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 0 && index < intervals.length() {
      state.interval = intervals[index].counter.to_double() /
        intervals[index].resolution.to_double()
      state.interval_counter = state.interval_counter + 1
      state.interval_pending = true
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_interval_fraction(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[
  Array[(@types.IntervalFraction, @types.IntervalQualifier)],
  @types.Status,
] {
  let state = state_of(self)
  let values : Array[(@types.IntervalFraction, @types.IntervalQualifier)] = []
  let qualifier = if state.interval_pending {
    @types.IntervalQualifier::INTERVAL_CHANGED
  } else {
    @types.IntervalQualifier::INTERVAL_UNCHANGED
  }
  for reference in value_references {
    values.push(
      if reference == 0 {
        (
          { counter: (state.interval * 1000.0).to_int64().reinterpret_as_uint64(), resolution: 1000UL },
          qualifier,
        )
      } else {
        ({ counter: 0UL, resolution: 1UL }, @types.IntervalQualifier::INTERVAL_NOT_YET_KNOWN)
      },
    )
  }
  state.interval_pending = false
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_boolean(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[Bool],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.boolv = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_boolean(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[Bool], @types.Status] {
  let state = state_of(self)
  let values : Array[Bool] = []
  for reference in value_references {
    values.push(if reference == 1 { state.boolv } else { false })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_int32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.i32v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_int32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for reference in value_references {
    values.push(if reference == 1 { state.i32v } else { 0 })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_int64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[Int64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.i64v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_int64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Int64], @types.Status] {
  let state = state_of(self)
  let values : Array[Int64] = []
  for reference in value_references {
    values.push(if reference == 1 { state.i64v } else { 0L })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_uint32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.u32v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_uint32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt], @types.Status] {
  let state = state_of(self)
  let values : Array[UInt] = []
  for reference in value_references {
    values.push(if reference == 1 { state.u32v } else { 0 })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_uint64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[UInt64],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.u64v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_uint64(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[UInt64], @types.Status] {
  let state = state_of(self)
  let values : Array[UInt64] = []
  for reference in value_references {
    values.push(if reference == 1 { state.u64v } else { 0UL })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_float32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[Float],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.f32v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_float32(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Float], @types.Status] {
  let state = state_of(self)
  let values : Array[Float] = []
  for reference in value_references {
    values.push(if reference == 1 { state.f32v } else { 0.0 })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_int8(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.i8v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_int8(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for reference in value_references {
    values.push(if reference == 1 { state.i8v } else { 0 })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_uint8(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : FixedArray[Byte],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.u8v = values[index].to_int()
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_uint8(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let values : Array[Byte] = []
  for reference in value_references {
    values.push(if reference == 1 { state.u8v.to_byte() } else { b'\x00' })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_int16(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[Int],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.i16v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_int16(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[Int], @types.Status] {
  let state = state_of(self)
  let values : Array[Int] = []
  for reference in value_references {
    values.push(if reference == 1 { state.i16v } else { 0 })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_uint16(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[UInt],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.u16v = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_uint16(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[UInt], @types.Status] {
  let state = state_of(self)
  let values : Array[UInt] = []
  for reference in value_references {
    values.push(if reference == 1 { state.u16v } else { 0 })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_string(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[String],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.stringv = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_string(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[String], @types.Status] {
  let state = state_of(self)
  let values : Array[String] = []
  for reference in value_references {
    values.push(if reference == 1 { state.stringv } else { "" })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::set_binary(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
  values : Array[FixedArray[Byte]],
) -> @types.Status {
  let state = state_of(self)
  for index, reference in value_references {
    if reference == 1 && index < values.length() {
      state.binaryv = values[index]
    }
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_binary(
  self : ScheduledExecutionInstance,
  value_references : Array[UInt],
) -> Result[Array[FixedArray[Byte]], @types.Status] {
  let state = state_of(self)
  let values : Array[FixedArray[Byte]] = []
  for reference in value_references {
    values.push(if reference == 1 { state.binaryv } else { [] })
  }
  Ok(values)
}

///|
pub fn ScheduledExecutionInstance::get_number_of_variable_dependencies(
  self : ScheduledExecutionInstance,
  vr : UInt,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  ignore(vr)
  Ok(0UL)
}

///|
pub fn ScheduledExecutionInstance::get_directional_derivative(
  self : ScheduledExecutionInstance,
  unknowns : Array[UInt],
  knowns : Array[UInt],
  seed : FixedArray[Double],
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  ignore(knowns)
  let values : Array[Double] = []
  for _, reference in unknowns {
    values.push(if reference == 2 && seed.length() > 0 { seed[0] * 2.0 } else { 0.0 })
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::get_adjoint_derivative(
  self : ScheduledExecutionInstance,
  unknowns : Array[UInt],
  knowns : Array[UInt],
  seed : FixedArray[Double],
) -> Result[FixedArray[Double], @types.Status] {
  ignore(self)
  ignore(knowns)
  let values : Array[Double] = []
  for _, reference in unknowns {
    values.push(if reference == 2 && seed.length() > 0 { seed[0] * 2.0 } else { 0.0 })
  }
  Ok(FixedArray::from_array(values))
}


///|
pub fn ScheduledExecutionInstance::get_fmu_state(
  self : ScheduledExecutionInstance,
) -> Result[FixedArray[Byte], @types.Status] {
  let state = state_of(self)
  let values : Array[Byte] = []
  let encoded = (state.y * 1000.0).to_int()
  for shift in [24, 16, 8, 0] {
    values.push(((encoded >> shift) & 0xFF).to_byte())
  }
  Ok(FixedArray::from_array(values))
}

///|
pub fn ScheduledExecutionInstance::set_fmu_state(
  self : ScheduledExecutionInstance,
  state : FixedArray[Byte],
) -> @types.Status {
  let slot = state_of(self)
  if state.length() >= 4 {
    let mut encoded = 0
    for index in 0..<4 {
      encoded = (encoded << 8) | state[index].to_int()
    }
    slot.y = encoded.to_double() / 1000.0
  }
  @types.Status::OK
}

///|
pub fn ScheduledExecutionInstance::get_number_of_continuous_states(
  self : ScheduledExecutionInstance,
) -> Result[UInt64, @types.Status] {
  ignore(self)
  Ok(1UL)
}
///|
pub fn ScheduledExecutionInstance::get_output_derivatives(
  self : ScheduledExecutionInstance,
  requests : Array[(UInt, UInt)],
) -> Result[FixedArray[Double], @types.Status] {
  let state = state_of(self)
  let values : Array[Double] = []
  for request in requests {
    let (reference, order) = request
    values.push(
      if reference == 1 { state.y * order.to_double() } else { 0.0 },
    )
  }
  Ok(FixedArray::from_array(values))
}
///|
pub fn ScheduledExecutionInstance::get_variable_dependencies(
  self : ScheduledExecutionInstance,
  dependent : UInt,
) -> Result[Array[@types.VariableDependency], @types.Status] {
  ignore(self)
  let values : Array[@types.VariableDependency] = []
  if dependent == 1 {
    values.push({
      dependent_value_reference: 1,
      element_index_of_dependent: 0,
      independent_value_reference: 0,
      element_index_of_independent: 0,
      kind: @types.DependencyKind::DEPENDENT,
    })
  }
  Ok(values)
}