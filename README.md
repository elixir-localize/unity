# Unity

An Elixir unit conversion calculator inspired by the Unix [`units`](https://www.gnu.org/software/units/) utility. Powered by [Localize](https://hexdocs.pm/localize) for unit conversion, arithmetic, and locale-aware output in 500+ locales. Use it as a library, as an interactive REPL, or as a command-line escript.

## Features

* **CLDR units** — 155 CLDR base units with full SI prefix support (thousands of prefixed variants).

* **GNU units definitions** — ~2,440 additional units imported from GNU units (league, hand, troyounce, lightsecond, ...).

* **Nonlinear conversions** — ~75 of them: decibel scales, temperature functions, wire gauges, density hydrometers, photographic exposure, atmospheric models and astronomical magnitudes.

* **Constants** — ~250 dimensionless constants (dozen, gross, avogadro, speed of light, ...).

* **Functions** — 36 built-in math functions including trig, hyperbolic, logarithmic, factorial, gcd and lcm.

* **Beyond conversion** — date and time arithmetic, percentage calculations, unit introspection and assertions.

* **Localized output** — results formatted in 500+ locales via CLDR.

## Supported Elixir and OTP versions

Unity requires **Elixir 1.17** or later on **OTP 26** or later, and is tested on every Elixir from 1.17 to 1.20 with each OTP it supports, up to OTP 29. The `unity` escript needs **Elixir 1.18** or later, where Mix learned to carry an application's `priv` directory inside an escript.

## Installation

Add `unity` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:unity, "~> 1.3.0"}
  ]
end
```

## Quick start

A session in the REPL or the escript:

```text
> 3 meters to feet
9.84252 feet

> 100 kg * 9.8 m/s^2
980 kilogram-meter-per-square-second

> 1|3 cup to mL
78.862746 milliliters

> 3.756 hours to h;min;s
3 hours, 45 minutes, 21.6 seconds

> sqrt(9 m^2)
3 meters

> locale de
info: locale set to de

> 1234.5 meter to kilometer
1,2345 Kilometer
```

## Three ways to use it

**As a library** — embed unit evaluation in any Elixir application:

```elixir
iex> {:ok, result, _env} = Unity.eval("3 meters to feet")
iex> result.value
9.84251968503937
iex> Unity.format(result)
{:ok, "9.84252 feet"}
```

**As a REPL** — interactive calculator with tab completion and history, started from `iex -S mix`:

```elixir
iex> Unity.Repl.start()
```

The REPL renders its help and listings as markdown through [Marcli](https://hex.pm/packages/marcli) when your project includes `{:marcli, "~> 0.3"}`, and as plain text otherwise. Unity does not bring Marcli, or the MDEx NIF it depends on, into your project.

**As a CLI** — an escript for single expressions, scripts and an interactive session:

```bash
mix escript.install hex unity
```

```bash
unity "3 meters to feet"
unity -v "1 gallon" "liters"
echo "100 celsius to fahrenheit" | unity
unity
```

Given no expression on a terminal, `unity` starts the interactive session, with line editing, tab completion and history kept in `~/.unity_history`. The escript carries Localize's English data; any other locale, named with `--locale` or taken from the environment, is downloaded from the Localize CDN on first use and cached in the user cache directory (`~/.cache/localize` on Linux, `~/Library/Caches/localize` on macOS). To build the escript from a checkout, run `MIX_ENV=prod mix escript.build`.

## A fun example from history

[The case of the 500-mile email](https://www.ibiblio.org/harris/500milemail.html) turns on how far light travels in three milliseconds. `lightsecond` is one of the GNU units definitions, so run `Unity.GnuUnitsImporter.import/0` first to make it available:

```text
> 3 millilightsecond to mile
558.847191 miles
```

## References

* [GNU units](https://www.gnu.org/software/units/) — the inspiration for Unity.

* [Numbat](https://github.com/sharkdp/numbat) — a statically typed programming language for scientific computations with first-class physical units.

* [Localize](https://hexdocs.pm/localize) — CLDR-based internationalization for Elixir, which powers Unity's unit engine.

## Documentation

* [Exploring Unity](https://hexdocs.pm/unity/exploring_unity.html) — a walkthrough of the expression language, the REPL and the command line, with examples.

* [GNU Units Conformance](https://hexdocs.pm/unity/conformance.html) — a feature-by-feature comparison with GNU units.

* [Importing GNU Units Definitions](https://hexdocs.pm/unity/importing_gnu_units_definitions.html) — loading the GNU units database into Localize's custom unit registry.

The full API reference is on [HexDocs](https://hexdocs.pm/unity).

## License

Unity is licensed under Apache 2.0, and the GNU units definitions it ships under GPL-3.0-or-later. See [LICENSE.md](https://github.com/elixir-localize/unity/blob/v1.3.0/LICENSE.md).
