///|
/// P5 integration: the data-driven rule matrix over the model-description
/// sample corpus in `tests/data/model-description/`.
///
/// Every sample file has exactly one row in `sample_cases`. The expected
/// codes were derived from the actual validator output, not from the file
/// names; the "sample corpus has no orphans" test walks the corpus tree
/// and fails when a file is missing from the table, so a sample cannot be
/// added or renamed without stating what it is expected to trigger.

///|
/// The expectation of one sample row.
priv enum Expectation {
  /// The sample must validate without producing any diagnostic.
  Clean
  /// The sample must produce exactly these rule codes, in report order,
  /// all with the given severity.
  Codes(Array[String], @schema.Severity)
}

///|
/// One row of the matrix: a sample file and what it must produce.
priv struct SampleCase {
  path : String
  expectation : Expectation
}

///|
/// The root of the sample corpus.
let sample_root : String = "tests/data/model-description"

///|
/// A sample that must validate without any finding.
fn clean(path : String) -> SampleCase {
  { path, expectation: Clean, }
}

///|
/// A sample that must produce the given rule codes as errors.
fn rules(path : String, codes : Array[String]) -> SampleCase {
  { path, expectation: Codes(codes, @schema.Error), }
}

///|
/// A sample that must produce the given rule codes as warnings.
fn warnings(path : String, codes : Array[String]) -> SampleCase {
  { path, expectation: Codes(codes, @schema.Warning), }
}

///|
/// The sample matrix, one row per file in the corpus.
///
/// `valid/` samples must be free of diagnostics; none of them produces a
/// warning either, so `clean` asserts an empty report. The
/// `invalid-structure/` samples fail during parsing: three of them report
/// the generic `STRUCTURE` code and the missing `guid` reports its own
/// rule MD-006. The `malicious/` samples must trip the security rules
/// MD-060 (DOCTYPE), MD-061 (XML limits) and MD-062 (unsafe identifier).
let sample_cases : Array[SampleCase] = [
  // valid/: no diagnostics at all.
  clean("tests/data/model-description/valid/fmi2-minimal.xml"),
  clean("tests/data/model-description/valid/fmi2-full.xml"),
  clean("tests/data/model-description/valid/fmi3-minimal.xml"),
  clean("tests/data/model-description/valid/fmi3-full.xml"),
  clean("tests/data/model-description/valid/fmi3-constant-dimension.xml"),
  // invalid-structure/: the parser rejects the document.
  rules(
    "tests/data/model-description/invalid-structure/fmi2-missing-guid.xml",
    ["MD-006"],
  ),
  rules(
    "tests/data/model-description/invalid-structure/fmi2-missing-modelstructure.xml",
    ["STRUCTURE"],
  ),
  rules(
    "tests/data/model-description/invalid-structure/fmi2-unknown-element.xml",
    ["STRUCTURE"],
  ),
  rules("tests/data/model-description/invalid-structure/fmi2-wrong-order.xml", [
    "STRUCTURE",
  ]),
  // malicious/: the security rules must fire.
  rules("tests/data/model-description/malicious/deep-nesting.xml", ["MD-061"]),
  rules("tests/data/model-description/malicious/fmi2-external-entity.xml", [
    "MD-060",
  ]),
  rules(
    "tests/data/model-description/malicious/modelidentifier-traversal.xml",
    ["MD-062"],
  ),
  // semantic-invalid/: exactly the rule the file name claims.
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md010-duplicate-variable-name.xml",
    ["MD-010"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md012-illegal-combination.xml",
    ["MD-012"],
  ),
  warnings(
    "tests/data/model-description/semantic-invalid/fmi2-md013-missing-start.xml",
    ["MD-013"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md014-min-gt-max.xml",
    ["MD-014", "MD-014"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md015-enumeration-without-type.xml",
    ["MD-015"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md016-unknown-declared-type.xml",
    ["MD-016"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md017-derivative-out-of-range.xml",
    ["MD-017"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md018-reinit-non-state.xml",
    ["MD-018"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md040-outputs-incomplete.xml",
    ["MD-040"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md040-unknown-index.xml",
    ["MD-040", "MD-040"],
  ),
  warnings(
    "tests/data/model-description/semantic-invalid/fmi2-md051-unknown-display-unit.xml",
    ["MD-051"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md053-duplicate-type-name.xml",
    ["MD-053"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md054-duplicate-enum-value.xml",
    ["MD-054"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi2-md062-unsafe-model-identifier.xml",
    ["MD-062"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md011-duplicate-vr.xml",
    ["MD-011", "MD-011"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md030-dimension-both.xml",
    ["MD-030"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md031-dimension-not-constant-or-structural.xml",
    ["MD-031"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md031-dimension-wrong-type.xml",
    ["MD-031"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md032-dimension-zero.xml",
    ["MD-032"],
  ),
  rules(
    "tests/data/model-description/semantic-invalid/fmi3-md045-unknown-dependency.xml",
    ["MD-045"],
  ),
]

///|
fn sample_io_message(error : @fs.IOError) -> String {
  match error {
    @fs.IOError(message) => message
  }
}

///|
/// Read one sample file as raw bytes.
fn read_sample(path : String) -> Bytes {
  @fs.read_file_to_bytes(path) catch {
    error =>
      abort("reading sample '" + path + "' failed: " + sample_io_message(error))
  }
}

///|
/// Validate one sample file and return its report.
fn validate_sample(path : String) -> @schema.ValidationReport {
  let (_, report) = @schema.parse_and_validate(read_sample(path))
  report
}

///|
/// The rendered diagnostics of a report, one per line.
fn render_report(report : @schema.ValidationReport) -> String {
  report.diagnostics().map(fn(d) { d.render() }).join(" | ")
}

///|
/// The rule codes of a report, in report order.
fn codes_of(report : @schema.ValidationReport) -> Array[String] {
  report.diagnostics().map(fn(d) { d.code() })
}

///|
/// Every sample file below `directory`, as paths relative to the repository
/// root. The walk is recursive so a new sub-directory is picked up
/// automatically.
fn collect_samples(directory : String) -> Array[String] {
  let entries = @fs.read_dir(directory) catch {
    error =>
      abort("listing '" + directory + "' failed: " + sample_io_message(error))
  }
  let found : Array[String] = []
  for entry in entries {
    let path = directory + "/" + entry
    let is_directory = @fs.is_dir(path) catch { _ => false }
    if is_directory {
      for nested in collect_samples(path) {
        found.push(nested)
      }
    } else if entry.has_suffix(".xml") {
      found.push(path)
    }
  }
  found.sort_by(fn(a, b) { a.compare(b) })
  found
}

///|
/// The rule code a semantic-invalid sample file name claims, e.g.
/// `fmi2-md010-duplicate-variable-name.xml` claims `MD-010`. Returns `None`
/// when the name does not follow the `fmiN-mdNNN-<slug>.xml` convention.
fn claimed_code(path : String) -> String? {
  let segments = path.split("/").map(fn(v) { v.to_owned() }).collect()
  let file = segments[segments.length() - 1]
  let stem = file.split(".").map(fn(v) { v.to_owned() }).collect()[0]
  let parts = stem.split("-").map(fn(v) { v.to_owned() }).collect()
  if parts.length() < 3 {
    return None
  }
  let tag = parts[1]
  if !tag.has_prefix("md") {
    return None
  }
  let digits = tag.split("d").map(fn(v) { v.to_owned() }).collect()
  if digits.length() != 2 || digits[1].length() != 3 {
    return None
  }
  Some("MD-" + digits[1])
}

///|
/// The slug of a semantic-invalid sample file name, e.g.
/// `duplicate-variable-name` for `fmi2-md010-duplicate-variable-name.xml`.
fn claimed_slug(path : String) -> String? {
  let segments = path.split("/").map(fn(v) { v.to_owned() }).collect()
  let file = segments[segments.length() - 1]
  let stem = file.split(".").map(fn(v) { v.to_owned() }).collect()[0]
  let parts = stem.split("-").map(fn(v) { v.to_owned() }).collect()
  if parts.length() < 3 {
    return None
  }
  let slug : Array[String] = []
  for index in 2..<parts.length() {
    slug.push(parts[index])
  }
  Some(slug.join("-"))
}

///|
/// Whether `slug` is lowercase kebab-case: dash-separated groups of
/// lowercase letters and digits.
fn is_kebab_case(slug : String) -> Bool {
  if slug.is_empty() {
    return false
  }
  for group in slug.split("-").map(fn(v) { v.to_owned() }).collect() {
    if group.is_empty() {
      return false
    }
    for ch in group {
      let lower = ch >= 'a' && ch <= 'z'
      let digit = ch >= '0' && ch <= '9'
      if !lower && !digit {
        return false
      }
    }
  }
  true
}

///|
/// Every sample produces exactly the diagnostics its row promises.
test "rule matrix: every sample produces its expected diagnostics" {
  for case in sample_cases {
    let report = validate_sample(case.path)
    match case.expectation {
      Clean =>
        assert_eq(
          report.diagnostics().length(),
          0,
          msg="'" +
            case.path +
            "' must validate cleanly, got: " +
            render_report(report),
        )
      Codes(expected, severity) => {
        let actual = codes_of(report)
        assert_eq(
          actual.length(),
          expected.length(),
          msg="'" +
            case.path +
            "' expected " +
            expected.join(",") +
            " but got " +
            actual.join(",") +
            " (" +
            render_report(report) +
            ")",
        )
        for index, code in expected {
          assert_eq(
            actual[index],
            code,
            msg="'" +
              case.path +
              "' diagnostic " +
              index.to_string() +
              " must be " +
              code,
          )
        }
        for diagnostic in report.diagnostics() {
          assert_eq(
            diagnostic.severity(),
            severity,
            msg="'" +
              case.path +
              "' has the wrong severity: " +
              diagnostic.render(),
          )
        }
      }
    }
  }
}

///|
/// The corpus and the matrix agree: no sample is left without a row, and no
/// row points at a file that is gone.
test "sample corpus has no orphans" {
  let on_disk = collect_samples(sample_root)
  assert_true(on_disk.length() > 0, msg="no sample found below " + sample_root)
  for path in on_disk {
    let covered = sample_cases.iter().any(fn(case) { case.path == path })
    assert_true(
      covered,
      msg="sample '" + path + "' has no row in the rule matrix",
    )
  }
  for case in sample_cases {
    assert_true(
      on_disk.contains(case.path),
      msg="the rule matrix references '" + case.path + "', which does not exist",
    )
  }
}

///|
/// A semantic-invalid sample is named after the rule it triggers, so the
/// file name and the validator can never drift apart unnoticed.
test "semantic-invalid sample names carry the rule they trigger" {
  for case in sample_cases {
    if !case.path.contains("/semantic-invalid/") {
      continue
    }
    let code = match claimed_code(case.path) {
      Some(code) => code
      None =>
        abort(
          "'" +
          case.path +
          "' does not follow the fmiN-mdNNN-<slug>.xml naming convention",
        )
    }
    let slug = match claimed_slug(case.path) {
      Some(slug) => slug
      None => abort("'" + case.path + "' has no slug")
    }
    assert_true(
      is_kebab_case(slug),
      msg="'" + case.path + "' has a slug that is not kebab-case: " + slug,
    )
    let report = validate_sample(case.path)
    assert_true(
      codes_of(report).contains(code),
      msg="'" +
        case.path +
        "' is named after " +
        code +
        " but produced: " +
        render_report(report),
    )
  }
}
