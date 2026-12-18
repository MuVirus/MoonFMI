# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project.

You can browse and install extra skills here:
<https://github.com/moonbitlang/skills>

## Project Structure

- MoonBit packages are organized per directory; each directory contains a
  `moon.pkg` file listing its dependencies. Each package has its files and
  blackbox test files (ending in `_test.mbt`) and whitebox test files (ending in
  `_wbtest.mbt`).

- In the toplevel directory, there is a `moon.mod` file listing module
  metadata.

## Coding convention

- MoonBit code is organized in block style, each block is separated by `///|`,
  the order of each block is irrelevant. In some refactorings, you can process
  block by block independently.

- Try to keep deprecated blocks in file called `deprecated.mbt` in each
  directory.

## Third-party dependencies

- Before adding a dependency, or upgrading an existing one, stop and tell the
  user first: why it is needed, the version you would pin, whether that is the
  latest release, its licence, how recently it was published, what the
  alternative is, and what happens without it. Only edit `moon.mod` after the
  user agrees.
- Keep the current inventory and the evaluation notes in
  `docs/research/moonbit-ecosystem.md` §13. Check versions against
  `https://mooncakes.io/api/v0/modules/<user>/<module>` instead of guessing.
- A library that exists but cannot be installed or is unmaintained does not
  count as available. Record the exact failure when a candidate is rejected.
- Standard library and already-present dependencies come first. Security
  limits (paths, sizes, compression ratio, entities) stay in our own code.

## Document deletions

- A deletion the user asked for is final. Do not restore the file or the
  roadmap/backlog entry from git, and do not re-create it because other
  documents still link to it — fix the links instead.
- When a tracked file is missing from the working tree, first check whether
  the deletion was intentional (the user asked for it in this session, or
  `docs/contract/decisions.md` or `docs/reports/` documents it). Only treat it as an unexplained loss when
  neither holds; "git has it, disk does not" is not evidence of a bug.
- `git checkout`/`git restore` on such a path silently discards the user's
  decision and puts the file back.

## Tooling

- `moon fmt` is used to format your code properly.

- `moon ide` provides project navigation helpers like `peek-def`, `outline`, and
  `find-references`. See $moonbit-agent-guide for details.

- `moon info` is used to update the generated interface of the package, each
  package has a generated interface file `.mbti`, it is a brief formal
  description of the package. If nothing in `.mbti` changes, this means your
  change does not bring the visible changes to the external package users, it is
  typically a safe refactoring.

- In the last step, run `moon info && moon fmt` to update the interface and
  format the code. Check the diffs of `.mbti` file to see if the changes are
  expected.

- Run `moon test` to check tests pass. MoonBit supports snapshot testing; when
  changes affect outputs, run `moon test --update` to refresh snapshots.

- Prefer `assert_eq` or `assert_true(pattern is Pattern(...))` for results that
  are stable or very unlikely to change. For snapshot tests that record
  structured debugging output, derive `Debug` and use `debug_inspect`, rather
  than deriving `Show` for debugging. For solid, well-defined results (e.g.
  scientific computations), prefer assertion tests. You can use
  `moon coverage analyze > uncovered.log` to see which parts of your code are
  not covered by tests.
