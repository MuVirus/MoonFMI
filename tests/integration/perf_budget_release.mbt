///|
/// Parsing budget for the 1 MB throughput check in release builds.
///
/// The P0 target is 100 ms. `Milky2018/xml@0.6.1` measures about 144 ms for a
/// 1.08 MB model description on the development machine (the wrapper itself
/// adds only ~4 ms), so the target is currently missed. The gap is tracked in
/// `docs/roadmap/risks.md` (R-05).
///
/// This gate is a backstop for gross regressions — accidental super-linear
/// behaviour — not the throughput target itself. The fine-grained check is
/// the median comparison in `docs/reports/perf-baseline.md` (G-03), which
/// flags a 20% median degradation.
///
/// The budget therefore needs headroom over the ~144 ms baseline, otherwise
/// a busy machine turns the gate into a coin flip: on 2026-12-04 the same
/// unchanged code measured 266 / 381 / 992 / 294 ms on a loaded machine and
/// aborted every time, while an idle machine passed. 1000 ms keeps roughly
/// 7x of headroom over the baseline (a quadratic regression would take
/// seconds) without turning a load spike into a failure.
pub fn perf_budget_ms() -> Int32 {
  1000
}
