defmodule Unity.InterpreterTest do
  use ExUnit.Case, async: true

  alias Unity.{Interpreter, Parser}

  defp eval!(input, environment \\ %{}) do
    {:ok, ast} = Parser.parse(input)

    case Interpreter.eval(ast, environment) do
      {:ok, result, env} -> {result, env}
      {:error, message} -> raise "evaluation failed: #{message}"
    end
  end

  defp eval_error(input, environment \\ %{}) do
    {:ok, ast} = Parser.parse(input)
    {:error, message} = Interpreter.eval(ast, environment)
    message
  end

  describe "basic unit creation" do
    test "creates a unit from quantity" do
      {result, _env} = eval!("3 meters")
      assert %Localize.Unit{value: 3, name: "meter"} = result
    end

    test "creates a unit from bare unit name" do
      {result, _env} = eval!("meter")
      assert %Localize.Unit{value: 1, name: "meter"} = result
    end

    test "resolves aliases" do
      {result, _env} = eval!("3 km")
      assert %Localize.Unit{value: 3, name: "kilometer"} = result
    end

    test "resolves abbreviations" do
      {result, _env} = eval!("60 mph")
      assert %Localize.Unit{value: 60, name: "mile-per-hour"} = result
    end
  end

  describe "conversion" do
    test "converts meters to feet" do
      {result, _env} = eval!("3 meters to feet")
      assert result.name == "foot"
      assert_in_delta result.value, 9.84252, 0.001
    end

    test "converts mph to km/h" do
      {result, _env} = eval!("60 mph to km/h")
      assert result.name == "kilometer-per-hour"
      assert_in_delta result.value, 96.5606, 0.001
    end

    test "converts gallons to liters" do
      {result, _env} = eval!("1 gallon to liters")
      assert result.name == "liter"
      assert_in_delta result.value, 3.78541, 0.001
    end

    test "converts celsius to fahrenheit" do
      {result, _env} = eval!("100 celsius to fahrenheit")
      assert result.name == "fahrenheit"
      assert_in_delta result.value, 212, 0.001
    end

    test "converts using arrow operator" do
      {result, _env} = eval!("3 m -> cm")
      assert result.name == "centimeter"
      assert_in_delta result.value, 300, 0.001
    end

    test "converts using in keyword" do
      {result, _env} = eval!("1 km in m")
      assert result.name == "meter"
      assert_in_delta result.value, 1000, 0.001
    end
  end

  describe "conversion to a unit expression" do
    test "multiplies and divides as an evaluated expression does" do
      for {input, name} <- [
            {"5 kg*m/s to m/s*kg", "kilogram-meter-per-second"},
            {"5 kg*m/s to m/(s/kg)", "kilogram-meter-per-second"},
            {"5 m/s/kg to m/s/kg", "meter-per-kilogram-second"},
            {"5 J to kg*(m/s)^2", "kilogram-square-meter-per-square-second"},
            {"5 J to kg*m^2/s^2", "kilogram-square-meter-per-square-second"},
            {"5 m^3 to m*m^2", "cubic-meter"},
            {"5 m to m^1", "meter"},
            {"5 / s to s^-1", "per-second"},
            {"5 / s to 1/s", "per-second"}
          ] do
        {result, _env} = eval!(input)
        assert {input, result.name} == {input, name}
        assert_in_delta result.value, 5, 1.0e-9, input
      end
    end

    test "keeps units of one kind as they are written" do
      {result, _env} = eval!("1 m^2 to m*ft")
      assert result.name == "foot-meter"
      assert_in_delta result.value, 3.28084, 0.00001
    end

    test "a power of a compound unit name raises all of it" do
      {result, _env} = eval!("1 (m/s)^2 to mph^2")
      assert result.name == "square-mile-per-square-hour"
      assert_in_delta result.value, 5.00396, 0.0001
    end

    test "a target that names no unit returns an error" do
      assert eval_error("5 m to 1") =~ "must name a unit"
      assert eval_error("5 m to m^0") =~ "must name a unit"
      assert eval_error("5 m to 2 ft") =~ "cannot resolve"
      assert eval_error("5 m to m^0.5") =~ "non-integer exponents"
      assert eval_error("5 m to blarg^2") =~ "unknown unit"
      assert eval_error("5 m to liter-per-100-kilometer^2") =~ "cannot convert to a power"
    end
  end

  describe "addition" do
    test "adds compatible units" do
      {result, _env} = eval!("3.5 km + 500 m")
      assert result.name == "kilometer"
      assert_in_delta result.value, 4.0, 0.001
    end

    test "adds feet and inches" do
      {result, _env} = eval!("12 ft + 3 in")
      assert result.name == "foot"
      assert_in_delta result.value, 12.25, 0.001
    end

    test "add then convert" do
      {result, _env} = eval!("12 ft + 3 in to ft")
      assert result.name == "foot"
      assert_in_delta result.value, 12.25, 0.001
    end

    test "adds bare numbers" do
      {result, _env} = eval!("3 + 4")
      assert result == 7
    end
  end

  describe "subtraction" do
    test "subtracts compatible units" do
      {result, _env} = eval!("10 km - 3 km")
      assert result.name == "kilometer"
      assert_in_delta result.value, 7.0, 0.001
    end

    test "subtracts bare numbers" do
      {result, _env} = eval!("10 - 3")
      assert result == 7
    end
  end

  describe "multiplication" do
    test "multiplies units" do
      {result, _env} = eval!("100 kg * 9.8 m/s^2")
      assert result.name == "kilogram-meter-per-square-second"
      assert_in_delta result.value, 980, 0.001
    end

    test "cancels units of one kind across a rate" do
      {result, _env} = eval!("60 mile-per-hour * 30 min")
      assert result.name == "mile"
      assert_in_delta result.value, 30, 1.0e-9
    end

    test "multiplies bare numbers" do
      {result, _env} = eval!("6 * 7")
      assert result == 42
    end
  end

  describe "division" do
    test "divides units" do
      {result, _env} = eval!("100 m / 10 s")
      assert result.name == "meter-per-second"
      assert_in_delta result.value, 10, 0.001
    end

    test "divides with per keyword" do
      {result, _env} = eval!("5 miles per hour")
      assert result.name == "mile-per-hour"
      assert_in_delta result.value, 5, 0.001
    end

    test "division by zero returns error" do
      message = eval_error("10 / 0")
      assert message =~ "division by zero"
    end
  end

  describe "exponentiation" do
    test "unit squared" do
      {result, _env} = eval!("9 m^2")
      assert result.name == "square-meter"
      assert result.value == 9
    end

    test "unit cubed" do
      {result, _env} = eval!("27 m^3")
      assert result.name == "cubic-meter"
      assert result.value == 27
    end

    test "an exponent after a quantity belongs to its unit" do
      for {input, value, name} <- [
            {"4 m^-1", 4, "per-meter"},
            {"4 m^1", 4, "meter"},
            {"5 m^4", 5, "pow4-meter"},
            {"5 m^(1+1)", 5, "square-meter"},
            {"5 mph^2", 5, "square-mile-per-square-hour"}
          ] do
        {result, _env} = eval!(input)
        assert {input, result.value, result.name} == {input, value, name}
      end

      assert {5, _env} = eval!("5 m^0")
    end

    test "a quantity in parentheses is raised with its value" do
      for {input, value, name} <- [
            {"(3 m)^1", 3, "meter"},
            {"(3 m)^2", 9, "square-meter"},
            {"(3 m)**2", 9, "square-meter"},
            {"2 (3 m)^2", 18, "square-meter"},
            {"(2 m)^3", 8, "cubic-meter"},
            {"(2 m)^5", 32, "pow5-meter"},
            {"(2 m)^-1", 0.5, "per-meter"},
            {"(2 m)^-2", 0.25, "per-square-meter"},
            {"(3 m^2)^2", 9, "pow4-meter"},
            {"(10 m/s)^2", 100, "square-meter-per-square-second"},
            {"(10 m/s)^-2", 0.01, "square-second-per-square-meter"}
          ] do
        {result, _env} = eval!(input)
        assert {input, result.name} == {input, name}
        assert_in_delta result.value, value, 1.0e-9, input
      end

      assert {1, _env} = eval!("(3 m)^0")
    end

    test "a variable is raised with its value, as multiplying it by itself" do
      {_, env} = eval!("let speed = 10 m/s")
      {square, _env} = eval!("speed^2", env)
      {product, _env} = eval!("speed * speed", env)
      assert square == product

      {energy, _env} = eval!("0.5 * 2 kg * speed^2 to J", env)
      assert energy.name == "joule"
      assert_in_delta energy.value, 100, 1.0e-9
    end

    test "a fractional power of a unit returns an error" do
      assert eval_error("9 m^0.5") =~ "non-integer exponents"
      assert eval_error("(9 m^2)^0.5") =~ "non-integer exponents"
    end

    test "concatenated exponent" do
      {result, _env} = eval!("9 cm3")
      assert result.name == "cubic-centimeter"
      assert result.value == 9
    end

    test "number exponentiation" do
      {result, _env} = eval!("2^10")
      assert_in_delta result, 1024, 0.001
    end
  end

  describe "functions" do
    test "sqrt of square unit" do
      {result, _env} = eval!("sqrt(9 m^2)")
      assert result.name == "meter"
      assert_in_delta result.value, 3.0, 0.001
    end

    test "sqrt of number" do
      {result, _env} = eval!("sqrt(16)")
      assert_in_delta result, 4.0, 0.001
    end

    test "abs of negative unit" do
      {result, _env} = eval!("abs(-5 m)")
      assert result.name == "meter"
      assert result.value == 5
    end

    test "round" do
      {result, _env} = eval!("round(3.7)")
      assert result == 4
    end

    test "ceil" do
      {result, _env} = eval!("ceil(3.2)")
      assert result == 4
    end

    test "floor" do
      {result, _env} = eval!("floor(3.7)")
      assert result == 3
    end

    test "sin" do
      {result, _env} = eval!("sin(0)")
      assert_in_delta result, 0.0, 0.001
    end

    test "sqrt of non-square unit returns error" do
      message = eval_error("sqrt(9 m^3)")
      assert message =~ "square root"
    end

    test "unknown function returns error" do
      message = eval_error("blarg(3)")
      assert message =~ "unknown function"
    end
  end

  describe "let bindings and variable references" do
    test "simple variable binding" do
      {_result, env} = eval!("let x = 3 m")
      assert %Localize.Unit{value: 3, name: "meter"} = env["x"]
    end

    test "variable reference in conversion" do
      {_, env} = eval!("let distance = 42.195 km")
      {result, _env} = eval!("distance to miles", env)
      assert result.name == "mile"
      assert_in_delta result.value, 26.219, 0.01
    end

    test "variable reference in arithmetic" do
      {_, env} = eval!("let x = 10 m")
      {result, _env} = eval!("x + 5 m", env)
      assert result.name == "meter"
      assert_in_delta result.value, 15, 0.001
    end

    test "underscore references previous result" do
      env = %{"_" => Localize.Unit.new!(10, "meter")}
      {result, _env} = eval!("_ to cm", env)
      assert result.name == "centimeter"
      assert_in_delta result.value, 1000, 0.001
    end

    test "underscore in arithmetic" do
      env = %{"_" => Localize.Unit.new!(10, "meter")}
      {result, _env} = eval!("_ + 5 m", env)
      assert result.name == "meter"
      assert_in_delta result.value, 15, 0.001
    end
  end

  describe "juxtaposition multiplication" do
    test "kg m evaluates to compound unit" do
      {result, _env} = eval!("kg m")
      assert result.name == "kilogram-meter"
    end

    test "kg m / s^2 evaluates correctly (juxtaposition higher than /)" do
      {result, _env} = eval!("kg m / s^2")
      assert result.name == "kilogram-meter-per-square-second"
    end

    test "(3 + 4) m evaluates to 7 meters" do
      {result, _env} = eval!("(3 + 4) * m")
      assert result.name == "meter"
      assert_in_delta result.value, 7, 0.001
    end

    test "parenthesized juxtaposition" do
      {result, _env} = eval!("(3 + 4) m")
      assert result.name == "meter"
      assert_in_delta result.value, 7, 0.001
    end
  end

  describe "measurement system conversion" do
    test "convert to us system" do
      {result, _env} = eval!("100 meter to us")
      assert result.name == "mile"
      assert_in_delta result.value, 0.0621, 0.001
    end

    test "convert to metric system" do
      {result, _env} = eval!("100 meter to metric")
      assert result.name == "kilometer"
      assert_in_delta result.value, 0.1, 0.001
    end

    test "convert celsius to us" do
      {result, _env} = eval!("100 celsius to us")
      assert result.name == "fahrenheit"
      assert_in_delta result.value, 212, 0.01
    end

    test "convert to imperial" do
      {result, _env} = eval!("100 meter to imperial")
      assert result.name == "mile"
    end

    test "convert to preferred uses locale" do
      Localize.put_locale(:de)
      {result, _env} = eval!("100 fahrenheit to preferred")
      assert result.name == "celsius"
      Localize.put_locale(:en)
    end

    test "convert to preferred honours the locale's -u-ms key" do
      Localize.put_locale("en-US-u-ms-metric")
      {result, _env} = eval!("100 fahrenheit to preferred")
      assert result.name == "celsius"
      Localize.put_locale(:en)
    end
  end

  describe "mixed-unit decomposition" do
    test "hours to h;min;s" do
      {result, _env} = eval!("3.756 hours to h;min;s")
      assert {:decomposed, parts} = result
      assert length(parts) == 3

      [hours, minutes, seconds] = parts
      assert hours.name == "hour"
      assert hours.value == 3
      assert minutes.name == "minute"
      assert minutes.value == 45
      assert_in_delta seconds.value, 21.6, 0.1
    end

    test "formats mixed-unit result" do
      {result, _env} = eval!("3.756 hours to h;min;s")
      assert {:ok, formatted} = Unity.Formatter.format(result)
      assert formatted =~ "hour"
      assert formatted =~ "minute"
      assert formatted =~ "second"
    end
  end

  describe "error handling" do
    test "unknown unit" do
      message = eval_error("3 frobnicators")
      assert message =~ "unknown unit"
      assert message =~ "frobnicator"
    end

    test "unknown unit with suggestion" do
      message = eval_error("3 meterz")
      assert message =~ "unknown unit"
      assert message =~ "Did you mean"
    end
  end

  describe "input it cannot compute returns an error" do
    test "domain and range errors" do
      for input <- ~w[sqrt(-1) ln(0) asin(2) atanh(1) gamma(0) lcm(0,0) mod(1,0)] do
        assert eval_error(input) =~ "undefined or out of range", input
      end

      assert eval_error("0 ^ -1") =~ "undefined or out of range"
      assert eval_error("10 ^ 400") =~ "undefined or out of range"
      assert eval_error("1.0e300 * 1.0e300") =~ "undefined or out of range"
    end

    test "a unit product past the float range is a Decimal" do
      {result, _env} = eval!("1.0e300 m * 1.0e300 m")
      assert result.name == "square-meter"
      assert Decimal.eq?(result.value, Decimal.new("1E+600"))
    end

    test "zero divisors" do
      for input <- ["1 m / 0 m", "1 / 0 m", "1 m / 0", "(0 m) ^ -1", "1|0"] do
        assert eval_error(input) =~ "division by zero", input
      end
    end

    test "a negative factorial and a zero starting percentage" do
      assert eval_error("factorial(-1)") =~ "must not be negative"
      assert eval_error("percentage_change(0, 1)") =~ "starting value is zero"
      assert eval_error("percentage_change(0 m, 1 m)") =~ "starting value is zero"
    end

    test "a float literal out of range" do
      assert eval_error("1.0e400 m") =~ "number out of range"
    end

    test "assert_eq on units past the float range" do
      large = "1.0e300 m * 1.0e300 m"
      assert {true, _env} = eval!("assert_eq(#{large}, #{large})")
      assert {true, _env} = eval!("assert_eq(1 m^2, 2 m^2, #{large})")
      assert eval_error("assert_eq(#{large}, 1 m^2)") =~ "assertion failed"
      assert eval_error("assert_eq(1 m^2, #{large})") =~ "assertion failed"
    end

    test "assert_eq on integers past the float range" do
      assert {true, _env} = eval!("assert_eq(factorial(200), factorial(200))")
      assert eval_error("assert_eq(factorial(200), 1)") =~ "assertion failed"
    end

    test "assert_eq within its tolerance" do
      assert {true, _env} = eval!("assert_eq(1 km, 1000 m)")
      assert {true, _env} = eval!("assert_eq(1 m, 1.05 m, 0.1)")
      assert {true, _env} = eval!("assert_eq(1 m, 1.05 m, 10 cm)")
      assert {true, _env} = eval!("assert_eq(10, 11, 1)")
      assert eval_error("assert_eq(1 m, 1.05 m)") =~ "assertion failed"
      assert eval_error("assert_eq(1 m, 1.05 m, 1 cm)") =~ "assertion failed"
      assert eval_error("assert_eq(10, 11)") =~ "assertion failed"
    end

    test "a duration past the float range" do
      assert eval_error("now() + 1.0e308 s * 10") =~ "out of range"
      assert eval_error("now() - 1.0e308 s * 10") =~ "out of range"
    end

    test "assert_eq on units that cannot be converted" do
      assert eval_error("assert_eq(1 m, 1 s)") =~ "not convertible"
      assert eval_error("assert_eq(1 m, 1 m, 1 s)") =~ "tolerance"
      assert eval_error("assert_eq(\"a\", 1)") =~ "cannot compare"
    end

    test "increase_by and decrease_by keep the unit" do
      {result, _env} = eval!("increase_by(100 meters, 15)")
      assert result.name == "meter"
      assert_in_delta result.value, 115, 1.0e-9

      {result, _env} = eval!("decrease_by(1000 kg, 5)")
      assert result.name == "kilogram"
      assert_in_delta result.value, 950, 1.0e-9
    end

    test "an environment that is not a map" do
      {:ok, ast} = Parser.parse("3 m")
      assert {:error, message} = Interpreter.eval(ast, nil)
      assert message =~ "environment"
    end

    test "input that is not a string" do
      for input <- [nil, :"", 123, %{}, ["3 m"]] do
        assert {:error, message} = Unity.eval(input)
        assert message =~ "must be a string"
      end
    end
  end
end
