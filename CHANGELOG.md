# Changelog

## v1.5.0 (2026-12-28)

### Bug Fixes

* A power raises the whole of a parenthesized quantity or a variable: `(3 m)^2` is 9 square meters, where it was 3, and `(10 m/s)^2` is 100 square meters per square second. `4 m^-1` is 4 per meter.

* A conversion target is read as the same expression is evaluated: `m/s*kg`, `m/(s/kg)`, `kg*(m/s)^2`, `s^-1` and `1/s` name the units they should, where they returned an error.

* `assert_eq` compares values past the float range, and adding a duration past it to a date returns an error, where both raised.

### Changed

* A value split over several units is written as the locale lists units: "5 Fuß, 10 Zoll und 2,25 Zoll" in German, where the parts were always joined with commas.

* Requires `localize ~> 1.17`, which cancels units of one kind across a rate: `60 mile-per-hour * 30 min` is 30 miles.

## v1.4.0 (2026-12-27)

### Enhancements

* `cc` is the cubic centimeter, as GNU `units` has it: `250 cc to mL` answers 250 milliliters.

### Bug Fixes

* The escript's `-f` loads a unit definitions file, where Localize refused every file in the `:prod` build the escript is.

## v1.3.0 (2026-12-07)

### Bug Fixes

* Evaluation returns an error where it raised: a domain or range error (`sqrt(-1)`, `ln(0)`, `10 ^ 400`), a zero divisor (`1 m / 0 m`), a negative factorial, a float literal out of range or an input that is not a string.

* `assert_eq(a, b)` fails for units that cannot be converted, where it compared their bare values (`assert_eq(1 m, 1 s)` was `true`), and `1|0` reports division by zero.

* `Unity.Formatter.format/2` returns an error for an `:output_format` it cannot apply (`%d` given a float) or an unknown `:format`, where it raised.

* `Unity.GnuUnitsImporter` finds its bundled definitions where the application runs, not where it was compiled, and `Unity.GnuUnitsImporter.export/2` returns an error for a path it cannot write.

### Changed

* Requires `localize ~> 1.12`.

* The package names `GPL-3.0-or-later` beside `Apache-2.0`, the licence of the GNU units definitions it ships in `priv/definitions.units`, and `LICENSE.md` carries their attribution.

* `to preferred` takes the measurement system from the whole locale, so a `-u-ms` key or `-u-rg` region override decides it (`en-US-u-ms-metric` converts to metric). The REPL's `locale` command echoes the validated locale (`de_AT` is `de-AT`).

## v1.2.0 (2026-10-28)

### Bug Fixes

* The escript starts: it carries Localize's data with `include_priv_for: [:localize]`, which Localize 1.4 reads from an escript, and downloads any other locale on first use. It needs Elixir 1.18 or later, where Mix learned to carry a `priv` directory in an escript.

* A conversion in the default format no longer crashes by applying `not/1` to an absent `--strict` switch.

* `-1` is the short form of `--one-line`, as the help says, where it was read as a negative number; `--list` without a category lists the categories.

* The escript's REPL starts on a terminal, where it read standard input because `:echo` is false under `-noshell`, runs in its own process as `:shell.start_interactive/1` requires, and ends the escript if it crashes.

* The REPL renders plain text when Marcli's NIF cannot load, as in an escript, and lays tables out in columns.

* A GNU definition that adds terms, such as `smoot 5 ft + 7 in`, resolves as the sum, where the importer multiplied the terms and registered `smoot` as an area. `smoot`, `standardgauge`, `arshin`, the shoe sizes and the `area_*` sums now import.

### Changed

* Localize `~> 1.4` is required, the first release that reads its data from inside an escript. CI builds the escript in `prod` and runs a conversion through it on every row.

* Marcli is a development dependency only, so neither a project depending on unity nor its escript carries MDEx, its NIF or Jason. The REPL uses Marcli when a project adds it.

## v1.1.0 (2026-08-16)

### Bug Fixes

* `Unity.Aliases.resolve/1` now resolves the plural of every CLDR unit, fixing `months`, `quarters`, `decades`, `centuries` and 100-odd others that failed while their singular resolved. Plurals are derived from the unit list by the new `Unity.Aliases.Plural` rather than hand-listed, so a unit added to CLDR gets its plural automatically.

* British spellings now resolve in the singular as well as the plural — `metre`, `kilometre` and `litre` previously failed while `kilometres` and `litres` worked.

* Plurals of SI-prefixed units such as `milliseconds` and `megabytes` now resolve.

* `Unity.Aliases.resolve/1` returns `{:error, :unknown_unit}` instead of raising when given a non-string.

* `Unity.Aliases.suggest/2` reports each unit under its CLDR name rather than whichever spelling scored best, so a typo no longer suggests a derived plural such as `nights`. Every spelling is still scored, so a typo close to an abbreviation or plural finds the unit.

* `Unity.Aliases.all_known_names/0` documented that it returned aliases as well as CLDR names; it returns only CLDR base unit names.

## v1.0.0 (2026-07-31)

### Changed

* Requires `localize ~> 1.0`. The previous requirement of `~> 0.9` excluded Localize 1.0.

## v0.7.0 (2026-05-10)

### Enhancements

* Added `gb` as an alias for `gigabyte` so it doesn't collide with GNU's `gilbert` after `Unity.GnuUnitsImporter.import/0`.

* Conversion errors now include each side's base-unit decomposition (e.g., `"gilbert" reduces to "ampere"`) so dimensional mismatches are obvious.

## v0.6.0 (2026-04-14)

### Enhancements

* Add (optional) dependency [marcli](https://hex.pm/packages/marcli) to support CLI coloring.

## v0.5.0 (2026-04-13)

### Enhancements

* Added 20 new math functions: hyperbolic trig (`sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`), two-argument functions (`atan2`, `hypot`, `gcd`, `lcm`, `min`, `max`, `mod`), and `factorial`/`gamma`.

* Hex (`0xFF`), octal (`0o77`), and binary (`0b1010`) number literals. Underscore digit separators (`1_000_000`, `0xFF_FF`) in all number formats.

* Tab completion for unit names, function names, REPL commands, and custom unit names.

* Date/time arithmetic: `now()`, `today()`, `datetime("2025-01-01T00:00:00Z")`, `unixtime(n)`, `timestamp(dt)`. DateTime subtraction yields duration; DateTime ± duration yields DateTime.

* String literal support in expressions (`"..."`) for function arguments.

* Zero-argument function calls (`now()`, `today()`).

* `assert_eq(a, b)` and `assert_eq(a, b, tolerance)` for verifying unit equivalences with automatic conversion and optional tolerance.

* Introspection functions: `unit_of(expr)`, `value_of(expr)`, `is_dimensionless(expr)`.

* Percentage functions: `increase_by(val, pct)`, `decrease_by(val, pct)`, `percentage_change(from, to)`. Work on both plain numbers and units.

* Variables with trailing digits (e.g., `t1`) now resolve correctly from the environment before falling back to concatenated-exponent parsing.

## v0.4.0 (2026-04-13)

### Enhancements

* Added 75 nonlinear (`:special`) conversion functions covering temperature scales (`tempc`, `tempf`, `tempreaumur`), decibel/logarithmic scales (`decibel`, `dBm`, `dBW`, `dBV`, `dBSPL`, `neper`, `bel`, `musicalcent`, `bril`), density hydrometers (`baume`, `twaddell`, `quevenne`, `pH`, `apidegree`), wire/screw/shotgun gauges, shoe and ring sizes, photographic exposure (EV100, APEX values), atmospheric models, astronomical magnitudes, gauge pressure, and geometry/network helpers.

* Special conversions work both as function calls (`tempc(100)` → `373.15 kelvin`) and as unit conversions (`100 tempc to fahrenheit` → `212 fahrenheit`).

* Refactored Beaufort scale from hardcoded logic to the general `:special` conversion mechanism.

* Total GNU Units coverage: ~2,440 linear units + 250 constants + 75 special conversions = ~2,760 used.

## v0.3.0 (2026-04-13)

### Bug Fixes

* Batch load custom units to avoid `:persistent_term` churn.

## v0.2.0 (2026-04-13)

### Bug Fixes

* REPL now has full line editing and history when started via `mix run -e "Unity.Repl.start()"`. Bootstraps the Erlang terminal driver via `shell:start_interactive/1` when not running under IEx. History is persisted to `~/.unity_history/`.

### Enhancements

* GNU Units importer now imports ~2,460 custom units (was ~1,700) and extracts ~250 dimensionless constants as `let` bindings.

* Added support for all CLDR unit categories including mass-density, voltage, electric-charge, illuminance, radioactivity, and other derived SI quantities.

* Added derived category mappings for compound SI quantities not in CLDR (specific-heat, volume-flow-rate, areal-density, thermal-conductivity, dynamic-viscosity, etc.).

* CLDR compound base unit strings now use correct component ordering (kilogram, meter, second, ampere, kelvin, ...) matching the CLDR `base_unit_to_quantity` keys.

* Added `bindings` REPL command to display current variable bindings.

* `import/1` now returns a `:constants` map of dimensionless values suitable for use as evaluation environment bindings.

## v0.1.0 (2026-04-11)

Initial release.

### Features

* NimbleParsec-based expression parser supporting integers, floats, rational numbers (`1|3`), unit names, arithmetic (`+`, `-`, `*`, `/`, `^`, `**`), `per`, conversion (`to`, `in`, `->`), parentheses, function calls, concatenated exponents (`cm3`), and juxtaposition multiplication (`kg m`).

* AST interpreter evaluating expressions against `Localize.Unit` and `Localize.Unit.Math`.

* Over 150 unit aliases mapping common abbreviations (m, km, ft, lb, mph, etc.) to CLDR unit identifiers, with fuzzy suggestions for unknown units via `String.jaro_distance/2`.

* Built-in functions: `sqrt`, `cbrt`, `abs`, `round`, `ceil`, `floor`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `ln`, `log`, `log2`, `exp`.

* Measurement system conversion targets: `to metric`, `to us`, `to uk`, `to imperial`, `to SI`, `to preferred`. The `preferred` keyword selects the measurement system appropriate for the current locale's territory.

* Variable bindings via `let name = expression` with subsequent reference by name.

* `_` (underscore) references the previous REPL result for chained conversions.

* Mixed-unit decomposition: `3.756 hours to h;min;s` → `3 hours, 45 minutes, 21.6 seconds`.

* Locale-aware output via `Localize.Unit.to_string/2` and `Localize.Number.to_string/2`. REPL `locale` command and CLI `--locale` flag for runtime locale switching.

* Interactive REPL with `help`, `list`, `search`, `conformable`, `info`, and `locale` commands. Command history persisted to `~/.units_history`.

* CLI entry point supporting single-expression evaluation, two-argument GNU-style conversion, verbose (`-v`), terse (`-t`), exponential (`-e`), digits (`-d`), output-format (`-o`), strict (`-s`), and one-line (`-1`) modes, stdin piping, `--conformable`, and `--list`.

* Reciprocal conversion line shown by default for conversions (suppressed with `--strict` or `--one-line`).

* Formatter with default, verbose, and terse output modes.

* User-friendly error messages with parse position indicators and fuzzy unit suggestions.
