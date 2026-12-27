defmodule Unity.Interpreter do
  @moduledoc """
  Evaluates ASTs produced by `Unity.Parser` by building `Localize.Unit`
  structs and applying operations via `Localize.Unit.Math`.

  The interpreter maintains an environment map for variable bindings
  (via `let`) and a special `_` binding for the previous result.

  """

  # Built-in functions. All unit-aware functions delegate to
  # Localize.Unit.Math; bare-number overloads use :math directly.
  @unit_functions %{
    "sqrt" => :sqrt,
    "cbrt" => :cbrt,
    "abs" => :abs,
    "round" => :round,
    "ceil" => :ceil,
    "floor" => :floor
  }

  @dimensionless_functions %{
    "sin" => :sin,
    "cos" => :cos,
    "tan" => :tan,
    "asin" => :asin,
    "acos" => :acos,
    "atan" => :atan,
    "ln" => :ln,
    "log" => :log,
    "log2" => :log2,
    "exp" => :exp,
    "sinh" => :sinh,
    "cosh" => :cosh,
    "tanh" => :tanh,
    "asinh" => :asinh,
    "acosh" => :acosh,
    "atanh" => :atanh
  }

  # Functions that operate on plain numbers only (not units).
  # Single-argument:
  @scalar_functions_1 ~w(factorial gamma)
  # Two-argument:
  @scalar_functions_2 ~w(atan2 hypot gcd lcm min max mod)

  @all_functions Map.keys(@unit_functions) ++
                   Map.keys(@dimensionless_functions) ++
                   @scalar_functions_1 ++
                   @scalar_functions_2

  # How far apart `assert_eq/2` lets two values be, relative to the first.
  @relative_tolerance 1.0e-9
  @relative_tolerance_inverse 1_000_000_000

  @typedoc "A value an expression evaluates to."
  @type result ::
          Localize.Unit.t()
          | number()
          | boolean()
          | String.t()
          | DateTime.t()
          | {:decomposed, [Localize.Unit.t()]}

  @typedoc "Variable bindings, including `_` for the previous result."
  @type env :: %{String.t() => result()}

  @doc """
  Evaluates a parsed AST in the given environment.

  ### Arguments

  * `ast` - the AST node from `Unity.Parser`.

  * `environment` - a map of variable bindings. Defaults to `%{}`.

  ### Returns

  * `{:ok, result, environment}` on success, where `result` is a
    `Localize.Unit.t()` or a number, and `environment` is the updated
    variable bindings.

  * `{:error, message}` on failure.

  ### Examples

      iex> {:ok, ast} = Unity.Parser.parse("3 meters to feet")
      iex> {:ok, result, _env} = Unity.Interpreter.eval(ast)
      iex> result.name
      "foot"

  """
  @spec eval(term(), env()) :: {:ok, result(), env()} | {:error, String.t()}
  def eval(ast, environment \\ %{})

  def eval(_ast, environment) when not is_map(environment) do
    {:error, "the environment must be a map of bindings, got: #{inspect(environment)}"}
  end

  # ── Let binding ──

  def eval({:let, name, expr}, environment) do
    case eval(expr, environment) do
      {:ok, value, environment} ->
        {:ok, value, Map.put(environment, name, value)}

      error ->
        error
    end
  end

  # ── Number literal ──

  def eval({:number, value}, environment) do
    {:ok, value, environment}
  end

  # ── String literal ──

  def eval({:string, value}, environment) do
    {:ok, value, environment}
  end

  # ── Variable reference ──

  def eval({:variable, name}, environment) do
    case Map.fetch(environment, name) do
      {:ok, value} -> {:ok, value, environment}
      :error -> {:error, "undefined variable: #{inspect(name)}"}
    end
  end

  # ── Unit name (bare unit, implicit quantity 1) ──
  # Check the environment first — the name might be a variable.

  def eval({:unit_name, name}, environment) do
    case Map.fetch(environment, name) do
      {:ok, value} ->
        {:ok, value, environment}

      :error ->
        case resolve_and_create(1, name) do
          {:ok, unit} -> {:ok, unit, environment}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  # ── Quantity (number + unit) ──
  # An exponent here belongs to the unit: `9 m^2` is 9 square meters.

  def eval({:quantity, value, {:power, unit_ast, exponent_ast}}, environment) do
    with {:ok, exponent, environment} <- eval(exponent_ast, environment),
         {:ok, unit, environment} <- eval({:quantity, 1, unit_ast}, environment),
         {:ok, power, environment} <- power_value(unit, exponent, environment) do
      scale_unit(power, value, environment)
    end
  end

  def eval({:quantity, value, unit_ast}, environment) do
    case resolve_unit_ast(unit_ast) do
      {:ok, unit_name} ->
        case Localize.Unit.new(value, unit_name) do
          {:ok, unit} -> {:ok, unit, environment}
          {:error, exception} -> {:error, Exception.message(exception)}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ── Conversion ──

  def eval({:convert, expr, {:preferred_system}}, environment) do
    with {:ok, value, environment} <- eval(expr, environment),
         {:ok, system} <- preferred_measurement_system() do
      convert_to_system(value, system, environment)
    end
  end

  def eval({:convert, expr, {:measurement_system, system}}, environment) do
    with {:ok, value, environment} <- eval(expr, environment) do
      convert_to_system(value, system, environment)
    end
  end

  def eval({:convert, expr, {:mixed_units, unit_asts}}, environment) do
    with {:ok, value, environment} <- eval(expr, environment) do
      decompose_value(value, unit_asts, environment)
    end
  end

  def eval({:convert, expr, target_ast}, environment) do
    with {:ok, value, environment} <- eval(expr, environment),
         {:ok, target_name} <- resolve_unit_ast(target_ast),
         {:ok, result} <- convert_value(value, target_name) do
      {:ok, result, environment}
    end
  end

  # ── Addition ──

  def eval({:add, left_ast, right_ast}, environment) do
    with {:ok, left, environment} <- eval(left_ast, environment),
         {:ok, right, environment} <- eval(right_ast, environment) do
      add_values(left, right, environment)
    end
  end

  # ── Subtraction ──

  def eval({:sub, left_ast, right_ast}, environment) do
    with {:ok, left, environment} <- eval(left_ast, environment),
         {:ok, right, environment} <- eval(right_ast, environment) do
      sub_values(left, right, environment)
    end
  end

  # ── Multiplication ──

  def eval({:mult, left_ast, right_ast}, environment) do
    with {:ok, left, environment} <- eval(left_ast, environment),
         {:ok, right, environment} <- eval(right_ast, environment) do
      mult_values(left, right, environment)
    end
  end

  # ── Division ──

  def eval({:div, left_ast, right_ast}, environment) do
    with {:ok, left, environment} <- eval(left_ast, environment),
         {:ok, right, environment} <- eval(right_ast, environment) do
      div_values(left, right, environment)
    end
  end

  # ── Power ──
  # For concatenated exponents like t1 → t^1, check if the full name
  # (e.g., "t1") is a variable before treating it as a unit power.

  def eval({:power, {:unit_name, base}, {:number, exp}} = ast, environment)
      when is_integer(exp) do
    full_name = base <> Integer.to_string(exp)

    case Map.fetch(environment, full_name) do
      {:ok, value} -> {:ok, value, environment}
      :error -> do_eval_power(ast, environment)
    end
  end

  def eval({:power, _, _} = ast, environment) do
    do_eval_power(ast, environment)
  end

  # ── Negation ──

  def eval({:negate, expr_ast}, environment) do
    with {:ok, value, environment} <- eval(expr_ast, environment) do
      negate_value(value, environment)
    end
  end

  # ── Function call ──

  def eval({:function, name, arg_asts}, environment) do
    {args, environment} =
      Enum.reduce_while(arg_asts, {[], environment}, fn ast, {acc, env} ->
        case eval(ast, env) do
          {:ok, value, env} -> {:cont, {[value | acc], env}}
          {:error, _} = error -> {:halt, {error, env}}
        end
      end)

    case args do
      {:error, _} = error ->
        error

      args ->
        args = Enum.reverse(args)
        apply_function(name, args, environment)
    end
  end

  # ── Literals the parser could not represent ──

  def eval({:error, :division_by_zero}, _environment) do
    {:error, "division by zero"}
  end

  def eval({:error, :number_out_of_range}, _environment) do
    {:error, "number out of range"}
  end

  # ── Catch-all ──

  def eval(ast, _environment) do
    {:error, "cannot evaluate: #{inspect(ast)}"}
  end

  defp do_eval_power({:power, base_ast, exp_ast}, environment) do
    with {:ok, base, environment} <- eval(base_ast, environment),
         {:ok, exponent, environment} <- eval(exp_ast, environment) do
      power_value(base, exponent, environment)
    end
  end

  # ── Unit name resolution ──

  defp resolve_unit_ast({:unit_name, name}) do
    case Unity.Aliases.resolve(name) do
      {:ok, cldr_name} ->
        {:ok, cldr_name}

      {:error, :unknown_unit} ->
        suggestions = Unity.Aliases.suggest(name)
        suggestion_text = format_suggestions(suggestions)
        {:error, "unknown unit: #{inspect(name)}#{suggestion_text}"}
    end
  end

  defp resolve_unit_ast(ast) do
    with {:ok, parts} <- unit_parts(ast) do
      parts_name(parts)
    end
  end

  # The units a unit expression multiplies and those it divides by, each a
  # list of unit names. A name holds one "per", with every unit after it
  # below the line, so an expression is taken apart to be put together
  # again: `m/s*kg` is `kilogram-meter-per-second`.
  defp unit_parts({:mult, left_ast, right_ast}) do
    with {:ok, {left_above, left_below}} <- unit_parts(left_ast),
         {:ok, {right_above, right_below}} <- unit_parts(right_ast) do
      {:ok, {left_above ++ right_above, left_below ++ right_below}}
    end
  end

  defp unit_parts({:div, left_ast, right_ast}) do
    with {:ok, {left_above, left_below}} <- unit_parts(left_ast),
         {:ok, {right_above, right_below}} <- unit_parts(right_ast) do
      {:ok, {left_above ++ right_below, left_below ++ right_above}}
    end
  end

  defp unit_parts({:power, base_ast, {:number, exponent}}) do
    with {:ok, name} <- resolve_unit_ast(base_ast),
         {:ok, unit, environment} <- new_unit(1, name, %{}),
         {:ok, power, _environment} <- power_value(unit, exponent, environment) do
      power_parts(power, name)
    end
  end

  defp unit_parts({:number, 1}) do
    {:ok, {[], []}}
  end

  defp unit_parts({:unit_name, _name} = ast) do
    with {:ok, name} <- resolve_unit_ast(ast) do
      {:ok, split_name(name)}
    end
  end

  defp unit_parts(other) do
    {:error, "cannot resolve unit expression: #{inspect(other)}"}
  end

  defp power_parts(%Localize.Unit{value: value, name: name}, _base_name) when value == 1 do
    {:ok, split_name(name)}
  end

  defp power_parts(1, _base_name) do
    {:ok, {[], []}}
  end

  # A constant in the unit, the 100 of `liter-per-100-kilometer`, goes into
  # the value of its power, which leaves no name for the power itself.
  defp power_parts(_power, base_name) do
    {:error, "cannot convert to a power of #{inspect(base_name)}"}
  end

  defp split_name("per-" <> below) do
    {[], [below]}
  end

  defp split_name(name) do
    case String.split(name, "-per-", parts: 2) do
      [above, below] -> {[above], [below]}
      [above] -> {[above], []}
    end
  end

  defp parts_name({[], []}) do
    {:error, "cannot convert to a number: the target must name a unit"}
  end

  # Localize names the product where multiplying the parts changes no
  # value: `m*m^2` is `cubic-meter`. Where it does, as for `m*ft`, the
  # parts are named as they were written.
  defp parts_name({above, below} = parts) do
    case multiply_parts(above, below) do
      {:ok, %Localize.Unit{value: value, name: name}, _environment} when value == 1 ->
        {:ok, name}

      _other ->
        {:ok, joined_name(parts)}
    end
  end

  defp multiply_parts(above, below) do
    with {:ok, product, environment} <- combine_parts(above, 1, &mult_values/3) do
      combine_parts(below, product, &div_values/3, environment)
    end
  end

  defp combine_parts(names, initial, operation, environment \\ %{}) do
    Enum.reduce_while(names, {:ok, initial, environment}, fn name, {:ok, product, environment} ->
      case combine_part(name, product, operation, environment) do
        {:ok, _product, _environment} = result -> {:cont, result}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp combine_part(name, product, operation, environment) do
    with {:ok, unit, environment} <- new_unit(1, name, environment) do
      operation.(product, unit, environment)
    end
  end

  defp joined_name({above, []}) do
    Enum.join(above, "-")
  end

  defp joined_name({[], below}) do
    "per-" <> Enum.join(below, "-")
  end

  defp joined_name({above, below}) do
    Enum.join(above, "-") <> "-per-" <> Enum.join(below, "-")
  end

  defp resolve_and_create(value, name) do
    case Unity.Aliases.resolve(name) do
      {:ok, cldr_name} ->
        case Localize.Unit.new(value, cldr_name) do
          {:ok, unit} -> {:ok, unit}
          {:error, exception} -> {:error, Exception.message(exception)}
        end

      {:error, :unknown_unit} ->
        suggestions = Unity.Aliases.suggest(name)
        suggestion_text = format_suggestions(suggestions)
        {:error, "unknown unit: #{inspect(name)}#{suggestion_text}"}
    end
  end

  defp format_suggestions([]) do
    ""
  end

  defp format_suggestions(suggestions) do
    names = Enum.map(suggestions, fn {name, _dist} -> inspect(name) end)
    "\n  Did you mean: #{Enum.join(names, ", ")}?"
  end

  # ── Conversion ──

  defp convert_value(%Localize.Unit{} = unit, target_name) do
    case Localize.Unit.convert(unit, target_name) do
      {:ok, result} ->
        {:ok, result}

      {:error, %Localize.UnitConversionError{reason: :not_convertible} = exception} ->
        {:error,
         Exception.message(exception) <> base_unit_diagnostic(exception.from, exception.to)}

      {:error, exception} when is_exception(exception) ->
        {:error, Exception.message(exception)}

      {:error, reason} ->
        {:error, "conversion error: #{inspect(reason)}"}
    end
  end

  defp convert_value(number, target_name) when is_number(number) do
    {:error,
     "cannot convert bare number #{number} to #{inspect(target_name)} — specify a source unit"}
  end

  # Appends the base-unit decomposition of each side when a conversion is
  # rejected. Helps the user see *why* the dimensions don't match — useful
  # when an alias resolves to something other than they expected.
  defp base_unit_diagnostic(from, to) do
    from_base = Localize.Unit.BaseUnit.base_unit(from)
    to_base = Localize.Unit.BaseUnit.base_unit(to)
    base_unit_lines(from, from_base, to, to_base)
  end

  defp base_unit_lines(from, {:ok, from_base}, to, {:ok, to_base}) when from_base != to_base do
    "\n  #{inspect(from)} reduces to #{inspect(from_base)}." <>
      "\n  #{inspect(to)} reduces to #{inspect(to_base)}."
  end

  defp base_unit_lines(_from, _from_base, _to, _to_base) do
    ""
  end

  # ── Measurement system conversion ──

  defp convert_to_system(%Localize.Unit{} = unit, system, environment) do
    case Localize.Unit.convert_measurement_system(unit, system) do
      {:ok, result} ->
        {:ok, result, environment}

      {:error, reason} ->
        {:error, format_math_error("convert to measurement system", reason)}
    end
  end

  defp convert_to_system(_value, _system, _environment) do
    {:error, "measurement system conversion requires a unit value"}
  end

  # The current locale's measurement system, honouring its `-u-ms` key and
  # `-u-rg` region override as well as its territory.
  defp preferred_measurement_system do
    locale = Localize.get_locale()

    case Localize.Unit.measurement_system_from_locale(locale) do
      {:ok, system} -> {:ok, system}
      {:error, exception} -> {:error, Exception.message(exception)}
    end
  end

  # ── Mixed-unit decomposition ──

  defp decompose_value(%Localize.Unit{} = unit, unit_asts, environment) do
    with {:ok, target_names} <- resolve_unit_list(unit_asts) do
      case Localize.Unit.decompose(unit, target_names) do
        {:ok, parts} ->
          {:ok, {:decomposed, parts}, environment}

        {:error, exception} when is_exception(exception) ->
          {:error, Exception.message(exception)}

        {:error, reason} ->
          {:error, "decomposition error: #{inspect(reason)}"}
      end
    end
  end

  defp decompose_value(_value, _unit_asts, _environment) do
    {:error, "mixed-unit decomposition requires a unit value"}
  end

  defp resolve_unit_list(unit_asts) do
    Enum.reduce_while(unit_asts, {:ok, []}, fn ast, {:ok, acc} ->
      case resolve_unit_ast(ast) do
        {:ok, name} -> {:cont, {:ok, acc ++ [name]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  # ── Arithmetic dispatch ──

  defp add_values(%Localize.Unit{} = left, %Localize.Unit{} = right, environment) do
    unit_math("add", fn -> Localize.Unit.Math.add(left, right) end, environment)
  end

  defp add_values(left, right, environment) when is_number(left) and is_number(right) do
    number_math("add", fn -> left + right end, environment)
  end

  # DateTime + duration (seconds) → DateTime
  defp add_values(%DateTime{} = dt, %Localize.Unit{} = duration, environment) do
    with {:ok, seconds} <- to_seconds(duration) do
      shift_datetime(dt, seconds, environment)
    end
  end

  defp add_values(%Localize.Unit{} = duration, %DateTime{} = dt, environment) do
    add_values(dt, duration, environment)
  end

  defp add_values(_left, _right, _environment) do
    {:error, "cannot add incompatible types"}
  end

  # DateTime - DateTime → duration in seconds
  defp sub_values(%DateTime{} = left, %DateTime{} = right, environment) do
    diff = DateTime.diff(left, right, :second)
    new_unit(diff, "second", environment)
  end

  # DateTime - duration → DateTime
  defp sub_values(%DateTime{} = dt, %Localize.Unit{} = duration, environment) do
    with {:ok, seconds} <- to_seconds(duration) do
      shift_datetime(dt, -seconds, environment)
    end
  end

  defp sub_values(%Localize.Unit{} = left, %Localize.Unit{} = right, environment) do
    unit_math("subtract", fn -> Localize.Unit.Math.sub(left, right) end, environment)
  end

  defp sub_values(left, right, environment) when is_number(left) and is_number(right) do
    number_math("subtract", fn -> left - right end, environment)
  end

  defp sub_values(_left, _right, _environment) do
    {:error, "cannot subtract incompatible types"}
  end

  defp mult_values(%Localize.Unit{} = left, %Localize.Unit{} = right, environment) do
    unit_math("multiply", fn -> Localize.Unit.Math.mult(left, right) end, environment)
  end

  defp mult_values(%Localize.Unit{} = unit, number, environment) when is_number(number) do
    unit_math("multiply", fn -> Localize.Unit.Math.mult(unit, number) end, environment)
  end

  defp mult_values(number, %Localize.Unit{} = unit, environment) when is_number(number) do
    unit_math("multiply", fn -> Localize.Unit.Math.mult(unit, number) end, environment)
  end

  defp mult_values(left, right, environment) when is_number(left) and is_number(right) do
    number_math("multiply", fn -> left * right end, environment)
  end

  defp mult_values(_left, _right, _environment) do
    {:error, "cannot multiply incompatible types"}
  end

  defp div_values(_left, right, _environment) when right == 0 do
    {:error, "division by zero"}
  end

  defp div_values(_left, %Localize.Unit{value: value}, _environment) when value == 0 do
    {:error, "division by zero"}
  end

  defp div_values(%Localize.Unit{} = left, %Localize.Unit{} = right, environment) do
    unit_math("divide", fn -> Localize.Unit.Math.div(left, right) end, environment)
  end

  defp div_values(%Localize.Unit{} = unit, number, environment) when is_number(number) do
    unit_math("divide", fn -> Localize.Unit.Math.div(unit, number) end, environment)
  end

  # number / unit → invert the unit then multiply by the number
  defp div_values(number, %Localize.Unit{} = unit, environment) when is_number(number) do
    with {:ok, inverted, environment} <-
           unit_math("divide", fn -> Localize.Unit.Math.invert(unit) end, environment) do
      unit_math("divide", fn -> Localize.Unit.Math.mult(inverted, number) end, environment)
    end
  end

  defp div_values(left, right, environment) when is_number(left) and is_number(right) do
    number_math("divide", fn -> left / right end, environment)
  end

  defp div_values(_left, _right, _environment) do
    {:error, "cannot divide incompatible types"}
  end

  # ── Power ──

  defp power_value(%Localize.Unit{} = unit, exponent, environment) when is_number(exponent) do
    int_exp = trunc(exponent)

    if int_exp != exponent do
      {:error, "non-integer exponents on units are not supported"}
    else
      power_unit(unit, int_exp, environment)
    end
  end

  defp power_value(base, exponent, environment) when is_number(base) and is_number(exponent) do
    number_math("raise to a power", fn -> :math.pow(base, exponent) end, environment)
  end

  defp power_value(_base, _exponent, _environment) do
    {:error, "cannot raise to non-numeric exponent"}
  end

  defp power_unit(_unit, 0, environment) do
    {:ok, 1, environment}
  end

  defp power_unit(%Localize.Unit{value: value}, exponent, _environment)
       when exponent < 0 and value == 0 do
    {:error, "division by zero"}
  end

  defp power_unit(unit, exponent, environment) when exponent < 0 do
    with {:ok, power, environment} <- power_unit(unit, -exponent, environment) do
      div_values(1, power, environment)
    end
  end

  defp power_unit(unit, 1, environment) do
    {:ok, unit, environment}
  end

  # By squaring, so a large exponent takes few multiplications.
  defp power_unit(unit, exponent, environment) do
    with {:ok, root, environment} <- power_unit(unit, div(exponent, 2), environment),
         {:ok, square, environment} <- mult_values(root, root, environment) do
      if rem(exponent, 2) == 0 do
        {:ok, square, environment}
      else
        mult_values(square, unit, environment)
      end
    end
  end

  # `value` of a unit, keeping `value` as it was written where the unit
  # stands for one of itself: `9 m^2` is 9 square meters, not 9.0.
  defp scale_unit(%Localize.Unit{value: one, name: name}, value, environment) when one == 1 do
    new_unit(value, name, environment)
  end

  defp scale_unit(unit, value, environment) do
    mult_values(unit, value, environment)
  end

  # ── Negation ──

  defp negate_value(%Localize.Unit{} = unit, environment) do
    unit_math("negate", fn -> Localize.Unit.Math.negate(unit) end, environment)
  end

  defp negate_value(number, environment) when is_number(number) do
    {:ok, -number, environment}
  end

  defp negate_value(_value, _environment) do
    {:error, "cannot negate a value that is not a number or a unit"}
  end

  # ── Arithmetic boundary ──
  #
  # `:math` and float arithmetic raise `ArithmeticError` for a result
  # outside their domain or range (`sqrt(-1)`, `0 ^ -1`, `10 ^ 400`), and
  # have no other API, so these two functions turn that error into an
  # error tuple. Everything else is checked before it is computed.

  defp unit_math(operation, function, environment) do
    case function.() do
      {:ok, result} -> {:ok, result, environment}
      {:error, reason} -> {:error, format_math_error(operation, reason)}
    end
  rescue
    ArithmeticError -> {:error, out_of_range(operation)}
  end

  defp number_math(operation, function, environment) do
    {:ok, function.(), environment}
  rescue
    ArithmeticError -> {:error, out_of_range(operation)}
  end

  defp out_of_range(operation) do
    "cannot #{operation}: the result is undefined or out of range"
  end

  defp new_unit(value, unit_name, environment) do
    case Localize.Unit.new(value, unit_name) do
      {:ok, unit} -> {:ok, unit, environment}
      {:error, exception} -> {:error, Exception.message(exception)}
    end
  end

  defp shift_datetime(dt, seconds, environment) do
    number_math(
      "add a duration",
      fn -> DateTime.add(dt, trunc(seconds), :second) end,
      environment
    )
  end

  # ── Built-in functions ──
  defp apply_function(name, [%Localize.Unit{} = unit], environment)
       when is_map_key(@unit_functions, name) do
    math_fn = Map.fetch!(@unit_functions, name)
    unit_math(name, fn -> apply(Localize.Unit.Math, math_fn, [unit]) end, environment)
  end

  defp apply_function(name, [n], environment)
       when is_map_key(@unit_functions, name) and is_number(n) do
    number_math(name, fn -> unit_function_result(name, n) end, environment)
  end

  defp apply_function(name, [%Localize.Unit{} = unit], environment)
       when is_map_key(@dimensionless_functions, name) do
    math_fn = Map.fetch!(@dimensionless_functions, name)
    unit_math(name, fn -> Localize.Unit.Math.apply_dimensionless(math_fn, unit) end, environment)
  end

  defp apply_function(name, [n], environment)
       when is_map_key(@dimensionless_functions, name) and is_number(n) do
    number_math(name, fn -> dimensionless_result(name, n) end, environment)
  end

  defp apply_function("factorial", [n], _environment) when is_number(n) and n < 0 do
    {:error, "cannot factorial: the argument must not be negative"}
  end

  # Single-argument scalar functions (plain numbers only)
  defp apply_function(name, [n], environment)
       when name in @scalar_functions_1 and is_number(n) do
    number_math(name, fn -> scalar_1_result(name, n) end, environment)
  end

  # Two-argument scalar functions (plain numbers only)
  defp apply_function(name, [a, b], environment)
       when name in @scalar_functions_2 and is_number(a) and is_number(b) do
    number_math(name, fn -> scalar_2_result(name, a, b) end, environment)
  end

  defp apply_function(name, _args, _environment) when name in @all_functions do
    {:error, "#{name}: invalid arguments (expected plain numbers)"}
  end

  # ── Assertions ──

  defp apply_function("assert_eq", [a, b], environment) do
    do_assert_eq(a, b, nil, environment)
  end

  defp apply_function("assert_eq", [a, b, tolerance], environment) do
    do_assert_eq(a, b, tolerance, environment)
  end

  # ── Date/time functions ──

  defp apply_function("now", [], environment) do
    {:ok, DateTime.utc_now(), environment}
  end

  defp apply_function("today", [], environment) do
    {:ok, Date.to_string(Date.utc_today()), environment}
  end

  defp apply_function("datetime", [str], environment) when is_binary(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _offset} -> {:ok, dt, environment}
      {:error, _} -> {:error, "invalid datetime: #{inspect(str)}"}
    end
  end

  defp apply_function("unixtime", [n], environment) when is_number(n) do
    case DateTime.from_unix(trunc(n)) do
      {:ok, dt} -> {:ok, dt, environment}
      {:error, _reason} -> {:error, "unixtime: #{n} is outside the supported range"}
    end
  end

  defp apply_function("timestamp", [%DateTime{} = dt], environment) do
    {:ok, DateTime.to_unix(dt), environment}
  end

  # ── Introspection ──

  defp apply_function("unit_of", [%Localize.Unit{} = unit], environment) do
    {:ok, unit.name, environment}
  end

  defp apply_function("value_of", [%Localize.Unit{value: value}], environment) do
    {:ok, value, environment}
  end

  defp apply_function("value_of", [n], environment) when is_number(n) do
    {:ok, n, environment}
  end

  defp apply_function("is_dimensionless", [%Localize.Unit{parsed: parsed}], environment) do
    result =
      case Localize.Unit.BaseUnit.base_unit(parsed) do
        {:ok, base} when base in ["revolution", "part"] -> true
        _ -> false
      end

    {:ok, result, environment}
  end

  defp apply_function("is_dimensionless", [n], environment) when is_number(n) do
    {:ok, true, environment}
  end

  # ── Percentage functions ──

  defp apply_function("increase_by", [%Localize.Unit{} = base, pct], environment)
       when is_number(pct) do
    unit_math("increase_by", fn -> Localize.Unit.Math.mult(base, 1 + pct / 100) end, environment)
  end

  defp apply_function("increase_by", [base, pct], environment)
       when is_number(base) and is_number(pct) do
    number_math("increase_by", fn -> base * (1 + pct / 100) end, environment)
  end

  defp apply_function("decrease_by", [%Localize.Unit{} = base, pct], environment)
       when is_number(pct) do
    unit_math("decrease_by", fn -> Localize.Unit.Math.mult(base, 1 - pct / 100) end, environment)
  end

  defp apply_function("decrease_by", [base, pct], environment)
       when is_number(base) and is_number(pct) do
    number_math("decrease_by", fn -> base * (1 - pct / 100) end, environment)
  end

  defp apply_function(
         "percentage_change",
         [%Localize.Unit{} = from, %Localize.Unit{} = to],
         environment
       ) do
    case Localize.Unit.convert(to, from.name) do
      {:ok, converted} ->
        percentage_change(from.value, converted.value, environment)

      {:error, _} ->
        {:error, "percentage_change: incompatible units"}
    end
  end

  defp apply_function("percentage_change", [from, to], environment)
       when is_number(from) and is_number(to) do
    percentage_change(from, to, environment)
  end

  # Special conversion function: tempC(100) → 373.15 kelvin
  defp apply_function(name, [arg], environment) when is_number(arg) do
    special_conversion(name, Localize.Unit.CustomRegistry.get(name), arg, environment)
  end

  defp apply_function(name, _args, _environment) do
    {:error, "unknown function: #{inspect(name)}"}
  end

  defp special_conversion(
         name,
         %{factor: :special, forward: {mod, fun}} = definition,
         arg,
         environment
       ) do
    with {:ok, result_value, environment} <-
           number_math(name, fn -> apply(mod, fun, [arg]) end, environment) do
      new_unit(result_value, definition.base_unit, environment)
    end
  end

  defp special_conversion(name, _definition, _arg, _environment) do
    {:error, "unknown function: #{inspect(name)}"}
  end

  defp unit_function_result("sqrt", n) do
    :math.sqrt(n)
  end

  defp unit_function_result("cbrt", n) do
    :math.pow(n, 1 / 3)
  end

  defp unit_function_result("abs", n) do
    Kernel.abs(n)
  end

  defp unit_function_result("round", n) do
    Kernel.round(n)
  end

  defp unit_function_result("ceil", n) do
    Kernel.ceil(n)
  end

  defp unit_function_result("floor", n) do
    Kernel.floor(n)
  end

  defp scalar_1_result("factorial", n) do
    factorial(n)
  end

  defp scalar_1_result("gamma", n) do
    gamma(n)
  end

  defp percentage_change(from, to, environment) do
    if from == 0 do
      {:error, "cannot percentage_change: the starting value is zero"}
    else
      number_math("percentage_change", fn -> (to - from) / from * 100 end, environment)
    end
  end

  defp dimensionless_result("sin", n) do
    :math.sin(n)
  end

  defp dimensionless_result("cos", n) do
    :math.cos(n)
  end

  defp dimensionless_result("tan", n) do
    :math.tan(n)
  end

  defp dimensionless_result("asin", n) do
    :math.asin(n)
  end

  defp dimensionless_result("acos", n) do
    :math.acos(n)
  end

  defp dimensionless_result("atan", n) do
    :math.atan(n)
  end

  defp dimensionless_result("ln", n) do
    :math.log(n)
  end

  defp dimensionless_result("log", n) do
    :math.log10(n)
  end

  defp dimensionless_result("log2", n) do
    :math.log2(n)
  end

  defp dimensionless_result("exp", n) do
    :math.exp(n)
  end

  defp dimensionless_result("sinh", n) do
    :math.sinh(n)
  end

  defp dimensionless_result("cosh", n) do
    :math.cosh(n)
  end

  defp dimensionless_result("tanh", n) do
    :math.tanh(n)
  end

  defp dimensionless_result("asinh", n) do
    :math.asinh(n)
  end

  defp dimensionless_result("acosh", n) do
    :math.acosh(n)
  end

  defp dimensionless_result("atanh", n) do
    :math.atanh(n)
  end

  defp scalar_2_result("atan2", a, b) do
    :math.atan2(a, b)
  end

  defp scalar_2_result("hypot", a, b) do
    :math.sqrt(a * a + b * b)
  end

  defp scalar_2_result("gcd", a, b) do
    Integer.gcd(trunc(a), trunc(b))
  end

  defp scalar_2_result("lcm", a, b) do
    lcm(trunc(a), trunc(b))
  end

  defp scalar_2_result("min", a, b) do
    min(a, b)
  end

  defp scalar_2_result("max", a, b) do
    max(a, b)
  end

  defp scalar_2_result("mod", a, b) do
    :math.fmod(a, b)
  end

  defp factorial(n) when is_integer(n) and n >= 0 do
    Enum.reduce(1..max(n, 1)//1, 1, &Kernel.*/2)
  end

  defp factorial(n) when is_float(n) do
    gamma(n + 1)
  end

  defp gamma(n) do
    if Code.ensure_loaded?(:math) and function_exported?(:math, :gamma, 1) do
      # A direct call would not compile on OTP < 27, where :math.gamma/1
      # does not exist; the guard above selects the fallback there.
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      apply(:math, :gamma, [n])
    else
      # Stirling's approximation for OTP < 27
      :math.sqrt(2 * :math.pi() / n) * :math.pow(n / :math.exp(1), n)
    end
  end

  defp lcm(a, b) do
    div(abs(a * b), Integer.gcd(a, b))
  end

  defp to_seconds(%Localize.Unit{} = unit) do
    case Localize.Unit.convert(unit, "second") do
      {:ok, %Localize.Unit{value: value}} when is_number(value) -> {:ok, value}
      {:ok, _past_the_float_range} -> {:error, "the duration is out of range"}
      {:error, _} -> {:error, "cannot convert #{unit.name} to a duration"}
    end
  end

  # ── Assertion helpers ──

  # A unit's value may be a `Decimal`, which Localize gives past the float
  # range, so units are subtracted and compared by Localize.
  defp do_assert_eq(a, b, tolerance, environment) do
    with {:ok, equal?} <- equal_within(a, b, tolerance) do
      if equal? do
        {:ok, true, environment}
      else
        {:error, "assertion failed: #{format_value(a)} != #{format_value(b)}"}
      end
    end
  end

  defp equal_within(%Localize.Unit{} = a, %Localize.Unit{} = b, tolerance) do
    with {:ok, converted} <- comparable_unit(b, a),
         {:ok, allowed} <- unit_tolerance(tolerance, a),
         {:ok, difference, _environment} <- sub_values(a, converted, %{}) do
      within?(difference, allowed)
    end
  end

  defp equal_within(a, b, tolerance) when is_number(a) and is_number(b) do
    with {:ok, tolerance} <- number_tolerance(tolerance),
         {:ok, equal?, _environment} <-
           number_math("assert_eq", fn -> numbers_within?(a, b, tolerance) end, %{}) do
      {:ok, equal?}
    end
  end

  defp equal_within(a, b, _tolerance) do
    {:error, "assert_eq: cannot compare #{format_value(a)} with #{format_value(b)}"}
  end

  defp comparable_unit(b, a) do
    case Localize.Unit.convert(b, a.name) do
      {:ok, converted} ->
        {:ok, converted}

      {:error, _reason} ->
        {:error,
         "assertion failed: #{format_value(a)} and #{format_value(b)} are not convertible"}
    end
  end

  defp unit_tolerance(nil, a) do
    with {:ok, allowed, _environment} <- mult_values(a, @relative_tolerance, %{}) do
      {:ok, allowed}
    end
  end

  defp unit_tolerance(tolerance, a) when is_number(tolerance) do
    {:ok, %{a | value: tolerance}}
  end

  defp unit_tolerance(%Localize.Unit{} = tolerance, a) do
    case Localize.Unit.convert(tolerance, a.name) do
      {:ok, converted} ->
        {:ok, converted}

      {:error, _reason} ->
        {:error,
         "assert_eq: the tolerance #{format_value(tolerance)} is not convertible to #{inspect(a.name)}"}
    end
  end

  defp unit_tolerance(tolerance, _a) do
    {:error, "assert_eq: invalid tolerance #{format_value(tolerance)}"}
  end

  defp within?(difference, allowed) do
    with {:ok, difference} <- Localize.Unit.Math.abs(difference),
         {:ok, allowed} <- Localize.Unit.Math.abs(allowed) do
      case Localize.Unit.compare(difference, allowed) do
        {:error, reason} -> {:error, format_math_error("assert_eq", reason)}
        order -> {:ok, order != :gt}
      end
    end
  end

  defp number_tolerance(tolerance) when is_nil(tolerance) or is_number(tolerance) do
    {:ok, tolerance}
  end

  defp number_tolerance(tolerance) do
    {:error, "assert_eq: invalid tolerance #{format_value(tolerance)}"}
  end

  defp numbers_within?(a, b, _tolerance) when a == b do
    true
  end

  # Integers are compared as integers, since one past the float range has
  # no float to take a relative tolerance of.
  defp numbers_within?(a, b, nil) when is_integer(a) and is_integer(b) do
    abs(a - b) * @relative_tolerance_inverse <= abs(a)
  end

  defp numbers_within?(a, b, nil) do
    abs(a - b) <= abs(a) * @relative_tolerance
  end

  defp numbers_within?(a, b, tolerance) do
    abs(a - b) <= abs(tolerance)
  end

  defp format_value(%Localize.Unit{} = u) do
    case Unity.Formatter.format(u) do
      {:ok, s} -> s
      _ -> inspect(u.value)
    end
  end

  defp format_value(v) do
    inspect(v)
  end

  defp format_math_error(operation, reason) when is_binary(reason) do
    "cannot #{operation}: #{reason}"
  end

  defp format_math_error(operation, reason) when is_exception(reason) do
    "cannot #{operation}: #{Exception.message(reason)}"
  end

  defp format_math_error(operation, reason) do
    "cannot #{operation}: #{inspect(reason)}"
  end
end
