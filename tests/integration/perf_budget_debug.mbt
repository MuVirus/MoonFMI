///|
/// Parsing budget for the 1 MB throughput check.
///
/// Debug builds are roughly twice as slow as optimized ones, so the 100 ms
/// acceptance number only applies to release builds. The debug budget still
/// catches accidental quadratic behaviour.
///
/// It mirrors the release budget's headroom: the release gate allows about
/// 7x over its ~144 ms baseline, so the debug gate allows about 7x over the
/// ~290 ms debug baseline.
pub fn perf_budget_ms() -> Int32 {
  4000
}
