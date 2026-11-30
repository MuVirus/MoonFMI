///|
/// Black-box integration tests (0.8.2): the four-quadrant Reference-FMUs
/// matrix — FMI 2/3 × CS/ME — driven exclusively through the public API of
/// `src/backend/native` + `src/sim` (`_test.mbt`, no wbtest helpers).
/// Assertions are invariants, not recorded trajectories: the deep
/// comparisons live in the whitebox integration files.
/// A missing corpus is a hard failure, not a skip: a silently skipped
/// quadrant would report green in CI without the FMU ever being exercised.
/// `MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1` is the explicit opt-out for
/// platforms whose FMU binaries cannot run.

///|
fn blackbox_io_message(error : @fs.IOError) -> String {
  match error {
    @fs.IOError(message) => message
  }
}

///|
fn blackbox_corpus(relative : String) -> Bytes? {
  match @env.get_env_var("MOONFMI_TEST_SKIP_PLATFORM_BINARIES") {
    Some("1") => return None
    _ => ()
  }
  let path = "tests/data/.cache/" + relative
  if !@fs.path_exists(path) {
    abort(
      "corpus '" +
      relative +
      "' is missing; run: moon run tests/data/fetch-fmus.mbtx --target native",
    )
  }
  let data = @fs.read_file_to_bytes(path) catch {
    error =>
      abort(
        "reading corpus '" +
        relative +
        "' failed: " +
        blackbox_io_message(error),
      )
  }
  Some(data)
}

///|
fn blackbox_skip(reason : String) -> Unit {
  println("SKIP: \{reason}")
}

///|
/// Absolute path under the current working directory (repo root when moon
/// runs the tests) — loaders want absolute temp directories.
fn blackbox_absolute(path : String) -> String {
  match @env.current_dir() {
    Some(directory) => directory + "/" + path
    None => path
  }
}

///|
/// Parses the host platform the way every loader call needs; aborts only
/// when the runtime reports an unknown platform, which nothing below can
/// work around.
fn blackbox_host() -> @fmi.HostPlatform {
  match @fmi.parse_host_platform(@native_backend.host_platform_name()) {
    Some(host) => host
    None => abort("unknown host platform")
  }
}

///|
/// True black-box Co-Simulation of the FMI 2 BouncingBall: 300 fixed
/// steps of 0.01 s, every recorded height on or above the ground, the
/// ball settled (h = v = 0) at t = 3 like the C reference host.
test "blackbox fmi2 cs bouncingball settles after three seconds" {
  let data = match blackbox_corpus("fmi2/BouncingBall.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: BouncingBall.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi2_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/bb-cs-\{@env.now()}"),
  ) catch {
    error => abort("loading BouncingBall failed: " + error.message())
  }
  let config = @sim.CsConfig::new(
    start_time=0.0,
    stop_time=3.0,
    step_size=0.01,
    record=[1U, 3U],
  )
  let result = @sim.run_cs_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 300)
  assert_eq(result.times().length(), 301)
  for row in 0..<301 {
    assert_true(
      result.series()[0][row] >= -0.000000001,
      msg="h below ground at row \{row}",
    )
  }
  assert_true(
    result.series()[0][300].abs() <= 0.000000001,
    msg="h(3)=\{result.series()[0][300]}",
  )
  assert_true(
    result.series()[1][300].abs() <= 0.000000001,
    msg="v(3)=\{result.series()[1][300]}",
  )
  loaded.dispose()
}

///|
/// True black-box Model Exchange of the FMI 2 Van der Pol oscillator with
/// RK4: 200 accepted steps on the grid, both states inside the limit
/// cycle's amplitude, no spurious events.
test "blackbox fmi2 me vanderpol stays on its limit cycle" {
  let data = match blackbox_corpus("fmi2/VanDerPol.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: VanDerPol.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi2_me_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/vdp-me-\{@env.now()}"),
  ) catch {
    error => abort("loading VanDerPol failed: " + error.message())
  }
  let config = @sim.MeConfig::new(
    start_time=0.0,
    stop_time=2.0,
    step_size=0.01,
    record=[1U, 3U],
    solver=Rk4,
    state_count=loaded.state_count,
    event_indicator_count=loaded.event_indicator_count,
  )
  let result = @sim.run_me_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 200)
  assert_eq(result.events(), 0)
  for row in 0..<=200 {
    for channel in 0..<2 {
      assert_true(
        result.series()[channel][row].abs() <= 3.0,
        msg="state outside the limit cycle at row \{row}",
      )
    }
  }
  loaded.dispose()
}

///|
/// True black-box Co-Simulation of the FMI 3 BouncingBall: same physical
/// invariants as the FMI 2 run, on the FMI 3 backend path.
test "blackbox fmi3 cs bouncingball keeps the ball above ground" {
  let data = match blackbox_corpus("fmi3/BouncingBall.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi3 BouncingBall.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi3_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/fmi3-bb-cs-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi3 BouncingBall failed: " + error.message())
  }
  let config = @sim.CsConfig::new(
    start_time=0.0,
    stop_time=1.0,
    step_size=0.01,
    record=[1U, 3U],
  )
  let result = @sim.run_cs_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 100)
  for row in 0..<=100 {
    assert_true(
      result.series()[0][row] >= -0.000000001,
      msg="h below ground at row \{row}",
    )
    assert_true(
      result.series()[1][row].abs() <= 10.0,
      msg="v out of range at row \{row}",
    )
  }
  loaded.dispose()
}

///|
/// True black-box Model Exchange of the FMI 3 BouncingBall: bounces stay
/// above ground and the ball is settled at t = 1 (its bounces die out
/// well inside one second), mirroring the FMI 2 ME behavior.
test "blackbox fmi3 me bouncingball bounces and settles" {
  let data = match blackbox_corpus("fmi3/BouncingBall.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi3 BouncingBall.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi3_me_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/fmi3-bb-me2-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi3 BouncingBall ME failed: " + error.message())
  }
  let config = @sim.MeConfig::new(
    start_time=0.0,
    stop_time=3.0,
    step_size=0.001,
    record=[1U, 3U],
    solver=Rk4,
    state_count=loaded.state_count,
    event_indicator_count=loaded.event_indicator_count,
  )
  let result = @sim.run_me_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  for row in 0..<=3000 {
    assert_true(
      result.series()[0][row] >= -0.000000001,
      msg="h below ground at row \{row}",
    )
  }
  // Three seconds settle the bounces (same horizon as the whitebox run).
  assert_true(
    result.series()[0][3000].abs() <= 0.0001,
    msg="h(3)=\{result.series()[0][3000]}",
  )
  assert_true(
    result.series()[1][3000].abs() <= 0.0001,
    msg="v(3)=\{result.series()[1][3000]}",
  )
  loaded.dispose()
}

///|
/// True black-box Co-Simulation of the FMI 2 Feedthrough: the model copies
/// its continuous input onto its continuous output, so the value written
/// before initialization has to come back on every communication point.
test "blackbox fmi2 cs feedthrough carries its input to its output" {
  let data = match blackbox_corpus("fmi2/Feedthrough.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi2 Feedthrough.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi2_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/ft2-cs-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi2 Feedthrough failed: " + error.message())
  }
  // Value reference 7 is the continuous input, 8 its output.
  loaded.instance().set_real_one(7U, 2.5)
  let config = @sim.CsConfig::new(
    start_time=0.0,
    stop_time=0.2,
    step_size=0.01,
    record=[8U],
  )
  let result = @sim.run_cs_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 20)
  assert_eq(result.times().length(), 21)
  for row in 0..<=20 {
    assert_true(
      (result.series()[0][row] - 2.5).abs() <= 0.000000001,
      msg="output at row \{row} is \{result.series()[0][row]}, expected 2.5",
    )
  }
  loaded.dispose()
}

///|
/// True black-box Model Exchange of the FMI 2 Dahlquist oscillator: the
/// model integrates `dx/dt = -x` from `x(0) = 1`, so RK4 has to track the
/// analytic decay `e^{-t}` and never leave the positive half line.
test "blackbox fmi2 me dahlquist tracks the analytic decay" {
  let data = match blackbox_corpus("fmi2/Dahlquist.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi2 Dahlquist.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi2_me_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/dq2-me-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi2 Dahlquist failed: " + error.message())
  }
  let config = @sim.MeConfig::new(
    start_time=0.0,
    stop_time=1.0,
    step_size=0.01,
    record=[1U],
    solver=Rk4,
    state_count=loaded.state_count,
    event_indicator_count=loaded.event_indicator_count,
  )
  let result = @sim.run_me_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 100)
  assert_eq(result.times().length(), 101)
  for row in 0..<=100 {
    let time = result.times()[row]
    let expected = @math.exp(-time)
    assert_true(
      (result.series()[0][row] - expected).abs() <= 0.000001,
      msg="x(\{time})=\{result.series()[0][row]} vs e^{-\{time}}=\{expected}",
    )
    assert_true(
      result.series()[0][row] > 0.0,
      msg="x(\{time}) left the positive half line",
    )
  }
  loaded.dispose()
}

///|
/// True black-box Co-Simulation of the FMI 3 Feedthrough over the String
/// and Binary channels: both are copied from the input to the output, and
/// the recorder has to carry them as their own series — a String is not a
/// number and a Binary is not text.
test "blackbox fmi3 cs feedthrough roundtrips string and binary outputs" {
  let data = match blackbox_corpus("fmi3/Feedthrough.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi3 Feedthrough.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi3_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/ft3-cs-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi3 Feedthrough failed: " + error.message())
  }
  // Value references 29/30 are the String input/output, 31/32 the Binary
  // ones; 8 is the Float64 output the model copies the input onto. The
  // payload carries an embedded NUL so a text interpretation would
  // truncate it.
  let payload = b"bin\x00ary"
  let instance = loaded.instance()
  instance.set_string_one(29U, "hello moonfmi")
  instance.set_binary([31U], [payload])
  let config = @sim.CsConfig::new(
    start_time=0.0,
    stop_time=0.1,
    step_size=0.01,
    record=[8U],
    record_strings=[30U],
    record_binaries=[32U],
  )
  let result = @sim.run_cs_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 10)
  assert_eq(result.string_series().length(), 1)
  assert_eq(result.binary_series().length(), 1)
  for row in 0..<=10 {
    assert_eq(result.string_series()[0][row], "hello moonfmi")
    assert_eq(result.binary_series()[0][row], payload)
  }
  loaded.dispose()
}

///|
/// True black-box Co-Simulation of the FMI 3 StateSpace model: its output
/// is an array variable, so the recorder has to split it into one series
/// per element instead of reading a single scalar.
test "blackbox fmi3 cs statespace records its array output per element" {
  let data = match blackbox_corpus("fmi3/StateSpace.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi3 StateSpace.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi3_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/ss3-cs-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi3 StateSpace failed: " + error.message())
  }
  // Value reference 10 is the output vector; it carries three elements.
  let config = @sim.CsConfig::new(
    start_time=0.0,
    stop_time=0.1,
    step_size=0.01,
    record=[],
    record_arrays=[{ value_reference: 10U, name: "y", element_count: 3, }],
  )
  let result = @sim.run_cs_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.steps(), 10)
  // One series per array element.
  assert_eq(result.series().length(), 3)
  for element in 0..<3 {
    assert_eq(result.series()[element].length(), 11)
    for row in 0..<=10 {
      assert_true(
        result.series()[element][row].abs() <= 10.0,
        msg="y[\{element}] at row \{row} is out of range",
      )
    }
  }
  loaded.dispose()
}

///|
/// True black-box Model Exchange of the FMI 3 Roberts oscillator: the
/// model has continuous states driven by time events, so the master has
/// to integrate it and survive the event without losing the state.
test "blackbox fmi3 me roberts integrates through its time events" {
  let data = match blackbox_corpus("fmi3/Roberts.fmu") {
    Some(data) => data
    None => {
      blackbox_skip(
        "MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1: fmi3 Roberts.fmu not run",
      )
      return
    }
  }
  let loaded = @native_backend.load_fmi3_me_fmu(
    data,
    host=blackbox_host(),
    temp_directory=blackbox_absolute(".moonfmi-tmp/rob3-me-\{@env.now()}"),
  ) catch {
    error => abort("loading fmi3 Roberts failed: " + error.message())
  }
  let config = @sim.MeConfig::new(
    start_time=0.0,
    stop_time=1.0,
    step_size=0.001,
    record=[2U, 4U, 6U],
    solver=Rk4,
    state_count=loaded.state_count,
    event_indicator_count=loaded.event_indicator_count,
  )
  let result = @sim.run_me_simulation(loaded.instance(), config~) catch {
    error => {
      let detail = error.message()
      loaded.dispose()
      abort("simulation failed: " + detail)
    }
  }
  assert_eq(result.series().length(), 3)
  // The three outputs stay finite over the whole run — an event that lost
  // the state would show up as a NaN or an infinity here.
  for channel in 0..<3 {
    for row in 0..<result.times().length() {
      assert_true(
        result.series()[channel][row].abs() <= 100.0,
        msg="channel \{channel} left its range at row \{row}",
      )
    }
  }
  loaded.dispose()
}
