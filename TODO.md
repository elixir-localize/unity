# TODO

Work planned for unity, the library, its REPL and its command-line escript.

## Open

* [ ] **Raise units with `Localize.Unit.Math.pow/2`** — `Unity.Interpreter` raises a unit by repeated multiplication and divides a number by a unit by inverting it, which Localize 1.18 will do itself. Needs that release on hex.

* [ ] **Compute plain numbers past the float range as Localize computes units** — `1.0e300 * 1.0e300` reports "undefined or out of range" because `Unity.Interpreter` multiplies floats, while `1.0e300 m * 1.0e300 m` gives `1E+600` square meters on Localize 1.14.0, which returns a `Decimal` there. Both should give the same answer.

* [ ] **Format the forward value with `-e` and `-o`** — the default and verbose formats apply them only to the reciprocal line. `-o` hands its format to `:io_lib.format/2`, so `%g` keeps trailing zeros.

* [ ] **Make the command line's error paths testable** — `Unity.CLI` halts the VM on an error, so no test can exercise an error path in process.

* [ ] **Read plural unit names in GNU definitions** — GNU resolves `miles`, `days` and `ustablespoons` by stripping the plural, which `Unity.GnuUnitsImporter.Resolver` does not, so `marathon 26 miles + 385 yards`, `lunarmonth` and `eggvolume` are skipped, with every other definition written in the plural.

* [ ] **Raise test coverage to the 90% that `mix test --cover` requires** — coverage is 45% (the REPL 2%, the command line 62%), so the lint row runs `mix test` without `--cover`, unlike the reference workflow.

## Done

* [x] **Correct powers, conversion targets and large comparisons** — `(3 m)^2` is 9 square meters, `to m/s*kg` names the unit it should, and `assert_eq` compares values past the float range. 2026-12-28, v1.5.0.

* [x] **Return errors, never raise, on input evaluation cannot compute** — `Unity.eval/2` and `Unity.Formatter.format/2` return an error for a domain or range error, a zero divisor, an inapplicable `-o` format or a non-string input. 2026-12-02.

* [x] **Resolve the bundled GNU units file at runtime** — `Unity.GnuUnitsImporter` finds `priv/definitions.units` with `Application.app_dir/2` when it runs, not when it compiles. 2026-12-02.

* [x] **Take the resolver's state out of the process dictionary** — `Unity.GnuUnitsImporter.Resolver` passes its definitions and prefix tables as a context map and threads its memo cache through each call. 2026-11-30.

* [x] **Release the escript fixes** — the escript carries Localize's data on `localize ~> 1.4`, and CI builds it in `prod` and runs a conversion. 2026-10-28, v1.2.0.

* [x] **Resolve a sum in a GNU definition as a sum** — the resolver splits a value at `+` and `-` outside parentheses and adds terms of one dimension, where it multiplied them; `smoot` is 1.7018 meters again. 2026-10-28, v1.2.0.
