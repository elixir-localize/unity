# Exploring Unity

This guide walks through Unity's features with hands-on examples — from basic conversions to GNU Units imports, nonlinear scales, date arithmetic, and localized output.

## Getting started

Unity can be used three ways: as an Elixir library, an interactive REPL, or a command-line tool.

### As a library

```elixir
iex> {:ok, result, _env} = Unity.eval("3 meters to feet")
iex> result.value
9.84251968503937

iex> Unity.format!(Unity.eval!("60 mph to km/h"))
"96.56064 kilometers per hour"
```

The `eval/2` function returns `{:ok, result, environment}` where `result` is a `Localize.Unit` struct (or a plain number) and `environment` carries variable bindings forward.

### As a REPL

Start it from `iex -S mix`:

```text
iex> Unity.Repl.start()
Unity v1.4.0 — type help for commands, quit to exit

> 3 meters to feet
9.84252 feet

> _ to inches
118.110236 inches
```

The REPL provides tab completion for unit names and functions, command history across sessions, and full line editing (arrow keys, Ctrl-A/E, etc.).

### As a CLI

Install the escript with `mix escript.install hex unity` (or build it from a checkout with `MIX_ENV=prod mix escript.build`) on Elixir 1.18 or later, then:

```bash
# Single conversion
./unity "3 meters to feet"

# Two-argument style (like GNU units)
./unity "3 meters" "feet"

# Verbose output (shows from = to)
./unity -v "1 gallon" "liters"

# Terse output (just the number, for scripting)
./unity -t "100 celsius" "fahrenheit"

# Pipe from stdin
echo "3 meters to feet" | ./unity

# List unit categories
./unity --list

# Find conformable units
./unity --conformable meter
```

## Expressions

### Arithmetic with units

Addition and subtraction require conformable (same-dimension) units. The result uses the first operand's unit:

```text
> 12 ft + 3 in
12.25 feet

> 10 km - 3000 meters
7 kilometers
```

Multiplication and division create compound units:

```text
> 100 kg * 9.8 m/s^2
980 kilogram-meters per square second

> 100 miles / 2 hours
50 miles per hour
```

Juxtaposition (space between factors) is implicit multiplication with higher precedence than `/`, matching GNU `units` behaviour:

```text
> kg m / s^2
1 kilogram-meter per square second
```

An exponent belongs to the unit it follows. Put the quantity in parentheses to raise its number too:

```text
> 3 m^2
3 square meters

> (3 m)^2
9 square meters

> (10 m/s)^2
100 square meters per square second
```

### Number formats

```text
> 1|3 cup to mL
78.862745 milliliters

> 0xFF
255

> 0b1010
10

> 1_000_000 meters to km
1,000 kilometers
```

Rational numbers use the `|` operator (`1|3` = one-third). Hex (`0xFF`), octal (`0o77`), and binary (`0b1010`) literals are supported. Underscores can separate digit groups for readability.

### Variables

```text
> let distance = 42.195 km
42.195 kilometers

> let time = 2 hours + 5 minutes + 30 seconds
2.091667 hours

> distance / time
20.172908 kilometers per hour

> bindings
  Name      Value
  _         20.172908 kilometers per hour
  distance  42.195 kilometers
  time      2.091667 hours
```

Variables persist across expressions within a session. The special variable `_` always holds the previous result.

### Conversion

Three conversion syntaxes are supported:

```text
> 100 celsius to fahrenheit
212 degrees Fahrenheit

> 100 celsius -> fahrenheit
212 degrees Fahrenheit

> 100 celsius in fahrenheit
212 degrees Fahrenheit
```

### Mixed-unit decomposition

Semicolons in the target decompose a value across multiple units:

```text
> 3.756 hours to h;min;s
3 hours, 45 minutes, 21.6 seconds

> 1.7 meters to ft;in
5 feet, 6.929134 inches
```

### Measurement systems

Convert to a locale's preferred unit system:

```text
> 100 meter to us
0.062137 miles

> 100 fahrenheit to metric
37.777778 degrees Celsius

> 100 meter to imperial
0.062137 miles
```

The `to preferred` target uses the current locale's measurement system:

```text
> locale de
info: locale set to de

> 100 fahrenheit to preferred
37,777778 Grad Celsius
```

A locale's `-u-ms` key and `-u-rg` region override take precedence over its territory, so `locale en-US-u-ms-metric` converts to metric.

## Unit names and aliases

Unity accepts CLDR unit names (`meter`, `kilogram`, `second`), over 150 common abbreviations, and SI-prefixed forms.

Every unit also accepts its English plural, so `3 months`, `2 centuries` and `500 milliseconds` read as naturally as the singular. Plurals are derived from the unit list rather than listed by hand, and irregular forms are handled: `feet`, `inches`, `centuries`, `solar-radii`. British spellings (`metre`, `kilometres`, `litre`) resolve too.

### Common aliases

| Alias | Unit |
|---|---|
| `m`, `km`, `cm`, `mm` | meter, kilometer, centimeter, millimeter |
| `ft`, `in`, `yd`, `mi` | foot, inch, yard, mile |
| `kg`, `g`, `lb`, `oz` | kilogram, gram, pound, ounce |
| `s`, `ms`, `min`, `h` | second, millisecond, minute, hour |
| `°C`, `°F`, `K` | celsius, fahrenheit, kelvin |
| `mph`, `kph`, `kn` | mile-per-hour, kilometer-per-hour, knot |
| `L`, `mL`, `gal`, `cup` | liter, milliliter, gallon, cup |
| `J`, `kJ`, `cal`, `kWh` | joule, kilojoule, calorie, kilowatt-hour |
| `W`, `kW`, `hp` | watt, kilowatt, horsepower |
| `Pa`, `atm`, `psi` | pascal, atmosphere, pound-force-per-square-inch |
| `Hz`, `kHz`, `MHz` | hertz, kilohertz, megahertz |
| `N`, `lbf` | newton, pound-force |

Unknown names produce fuzzy suggestions:

```text
> 3 secnd to minutes
error: ** Unknown unit: "secnd"
  Did you mean: "second", "decade"?
```

### SI prefixes on custom units

After importing GNU Units definitions, SI prefixes work on custom units automatically:

```text
> 1 lightsecond to km
299,792.458 kilometers

> 1 millilightsecond to meters
299,792.458 meters

> 1 kilofurlong to miles
125 miles
```

Power prefixes also work:

```text
> 5 square-smoot to square-meter
14.480616 square meters
```

## Functions

### Dimension-aware functions

These operate on units and adjust dimensions accordingly:

```text
> sqrt(9 m^2)
3 meters

> cbrt(27 cubic-meter)
3 meters

> abs(-5 kg)
5 kilograms

> round(3.756 hours)
4 hours
```

`sqrt` requires even powers on all dimensions; `cbrt` requires powers divisible by 3.

### Dimensionless functions

Trigonometric, hyperbolic, and logarithmic functions require dimensionless input (angles or ratios):

```text
> sin(90 degree)
1

> cos(0 radian)
1

> sinh(1)
1.175201

> ln(100 percent)
0
```

Passing a dimensioned value is an error:

```text
> sin(3 meters)
error: ** Cannot sin: Expected a dimensionless unit for sin, got: "meter"
```

### Two-argument functions

```text
> atan2(1, 1)
0.785398

> hypot(3, 4)
5

> gcd(12, 8)
4

> lcm(4, 6)
12

> min(3, 7)
3

> max(3, 7)
7

> mod(10, 3)
1

> factorial(10)
3,628,800
```

### Introspection

```text
> unit_of(9.8 m/s^2)
meter-per-square-second

> value_of(42 kg)
42

> is_dimensionless(45 degree)
true

> is_dimensionless(3 meters)
false
```

### Percentages

```text
> increase_by(100 meters, 15)
115 meters

> decrease_by(1000 kg, 5)
950 kilograms

> percentage_change(50 km, 75 km)
50
```

### Date and time

```text
> now()
2026-04-13T18:30:00.000000Z

> let launch = datetime("2025-03-15T09:00:00Z")
2025-03-15T09:00:00Z

> now() - launch
34,075,800 seconds

> _ to days
394.395833 days

> launch + 365 days
2026-03-15T09:00:00Z

> unixtime(0)
1970-01-01T00:00:00Z

> timestamp(launch)
1,742,029,200

> today()
2026-04-13
```

### Assertions

Verify unit equivalences, useful for teaching and spot-checking:

```text
> assert_eq(12 inch, 1 foot)
true

> assert_eq(1 mile, 1.60934 km, 1 meter)
true

> assert_eq(1 meter, 1 foot)
error: ** Error: assertion failed: 1 meter != 1 foot
```

The optional third argument is a tolerance.

## Importing GNU Units

The `Unity.GnuUnitsImporter` parses the GNU `units` definition file and registers ~2,760 entries: ~2,440 linear units, ~250 dimensionless constants, and ~75 nonlinear conversion functions.

```elixir
iex> {:ok, stats} = Unity.GnuUnitsImporter.import()
iex> stats.imported
2441
iex> map_size(stats.constants)
253
```

After importing, thousands of additional units become available:

```text
> 1 league to miles
3 miles

> 1 hand to inches
4 inches

> 1 troyounce to grams
31.103477 grams
```

### Nonlinear conversions

Imported functions work both as function calls and as unit conversions:

```text
> tempc(100)
373.15 kelvins

> 100 tempc to fahrenheit
212 degrees Fahrenheit

> dbm(0)
0.001 kilogram-square meters per cubic second

> wiregauge(12)
0.002053 meters

> baume(10)
1,074.074074 kilograms per cubic meter

> ph(7)
0.0001 items per cubic meter
```

### Constants as bindings

Dimensionless constants are returned as a map suitable for `let` bindings:

```elixir
iex> {:ok, stats} = Unity.GnuUnitsImporter.import()
iex> {:ok, result, _} = Unity.eval("dozen * 3 meters", stats.constants)
iex> result.value
36.0
```

The REPL and the command line start without these bindings, so the constants are for library use.

### Exporting for repeatable loading

Export the definitions to a file once, then load that file at application startup without re-parsing:

```elixir
iex> Unity.GnuUnitsImporter.export("priv/gnu_units.exs")
{:ok, 2487}
iex> Localize.Unit.load_custom_units("priv/gnu_units.exs")
{:ok, 2441}
```

The file is Elixir code that runs when it is loaded, so load only files you trust. For that reason Localize refuses to load one in the `:prod` environment, a release included, until your application sets `config :localize, allow_runtime_unit_files: true` in `config/runtime.exs`. The escript sets it already.

The CLI supports loading via the `-f` flag:

```bash
./unity -f priv/gnu_units.exs "3 smoots to meters"
```

## Localization

Unity produces locale-aware output via Localize's CLDR data. Number formatting, unit names, and plural forms adapt to the locale.

### Switching locales

In the REPL:

```text
> 1234.5 meter to kilometer
1.2345 kilometers

> locale de
info: locale set to de

> 1234.5 meter to kilometer
1,2345 Kilometer

> locale ja
info: locale set to ja

> 1234.5 meter to kilometer
1.2345 キロメートル

> locale fr
info: locale set to fr

> 2.5 kilogram
2,5 kilogrammes
```

From the CLI:

```bash
./unity --locale de "1234.5 meter to kilometer"
```

```text
1,2345 Kilometer
	/ 0,810045
```

From the library:

```elixir
iex> result = Unity.eval!("2.5 kilogram")
iex> Unity.format!(result, locale: :de)
"2,5 Kilogramm"
iex> Unity.format!(result, locale: :ja)
"2.5 キログラム"
```

### Plural-aware formatting

CLDR formatting automatically selects the correct plural form:

```text
> 1 kilometer
1 kilometer

> 2 kilometer
2 kilometers

> locale de
info: locale set to de

> 1 kilometer
1 Kilometer

> 2 kilometer
2 Kilometer
```

(German doesn't pluralise "Kilometer" — CLDR handles this correctly.)

### Output formats

The default format shows the value and unit name, then the reciprocal on a second line:

```bash
./unity "3 meters to feet"
```

```text
9.84252 feet
	/ 0.1016
```

The other formats, each shown with its output for `3 meters to feet` (and `1 light-year to km` for `-e`):

| Flags | Output | Shows |
|---|---|---|
| `-1` | `9.84252 feet` | the forward conversion only |
| `-v` | `3 meters to feet = 9.84252 feet` | the expression and its result |
| `-t` | `9.84252` | the bare number |
| `-d 2 -1` | `9.84 feet` | two fractional digits |
| `-t -e` | `9.46073E12` | the bare number in scientific notation |
| `-t -o "%.10g"` | `9.842519685` | the bare number in a printf-style format |

`-e` and `-o` shape the bare number: in the default and verbose formats they apply to the reciprocal line only, which is an open item in `TODO.md`.

## REPL commands

| Command | Description |
|---|---|
| `help` | Show syntax help and available commands |
| `bindings` | Show current variable bindings |
| `list` | List unit categories |
| `list length` | List units in a category |
| `search text` | Search unit names containing text |
| `conformable meter` | List units convertible with meter |
| `info meter` | Show unit info, aliases, and conformable units |
| `locale de` | Switch display locale |
| `quit` / `exit` | Exit the REPL |

Tab completion works for unit names, function names, and commands.

## Operator precedence

From highest to lowest:

| Precedence | Operators |
|---|---|
| 1 | `^`, `**`, concatenated exponent (`cm3`) |
| 2 | juxtaposition (space = implicit `*`) |
| 3 | `*`, `/`, `per` |
| 4 | `+`, `-` |
| 5 | `to`, `in`, `->` (conversion) |
