///|
/// Extraction-layer entry-name rules (task C-03). The check itself is
/// private to this package, so the whitebox test calls it directly.

///|
test "traversal and drive markers make an entry name unsafe" {
  assert_true(is_unsafe_entry_name(""))
  assert_true(is_unsafe_entry_name("../evil.dll"))
  assert_true(is_unsafe_entry_name("model..xml"))
  assert_true(is_unsafe_entry_name("C:/evil.dll"))
}

///|
test "ordinary FMU entry names are safe" {
  assert_false(is_unsafe_entry_name("modelDescription.xml"))
  assert_false(is_unsafe_entry_name("binaries/win64/x.dll"))
}

///|
test "extraction refuses an entry only the extraction layer rejects" {
  // "evil..dll" contains ".." but is not a ".." path component, so the ZIP
  // layer accepts it while the extraction layer treats it as unsafe.
  let archive = @zip.ZipArchive::open(
    @zip.build_deterministic_zip([
      ("modelDescription.xml", Bytes::from_array([b'<'])),
      ("evil..dll", Bytes::from_array([b'x'])),
    ]),
  )
  @fs.create_dir(".moonfmi-tmp") catch {
    _ => ()
  }
  let directory = ".moonfmi-tmp/extract-wbtest-unsafe-entry"
  @fs.remove_dir(directory) catch {
    _ => ()
  }
  let observed = try {
    let _ = extract_fmu_to_directory(archive, directory)
    None
  } catch {
    UnsafeEntry(name~) => Some(name)
    _ => None
  }
  assert_eq(observed, Some("evil..dll"))
  @fs.remove_dir(directory) catch {
    _ => ()
  }
}
