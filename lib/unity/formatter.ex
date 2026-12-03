defmodule Unity.Formatter do
  @moduledoc """
  Formats evaluation results for display in terse, verbose, or
  locale-aware modes.

  The formatter delegates to `Localize.Unit.to_string/2` for unit
  formatting and `Localize.Number.to_string/2` for bare numbers.

  """

  @type format :: :default | :verbose | :terse
  @type options :: [
          format: format(),
          locale: atom() | String.t(),
          input: String.t(),
          digits: pos_integer(),
          exponential: boolean(),
          output_format: String.t(),
          show_reciprocal: boolean()
        ]

  @default_max_fractional_digits 6

  @doc """
  Formats a result value for display.

  ### Arguments

  * `result` is any value `Unity.Interpreter.eval/2` returns: a
    `Localize.Unit.t()`, a number, a decomposed list of units, a
    `DateTime.t()`, a boolean or a string.

  * `options` is a keyword list of formatting options.

  ### Options

  * `:format` - output format. `:default` shows the value and unit name,
    `:verbose` shows `from = to` format, `:terse` shows only the numeric
    value. Defaults to `:default`.

  * `:locale` - locale for number and unit formatting. Defaults to the
    current process locale.

  * `:input` - the original input string, used in verbose mode.

  * `:digits` - maximum number of fractional digits to display.
    Defaults to 6.

  * `:exponential` - if `true`, format numbers in scientific notation.
    Defaults to `false`.

  * `:output_format` - a printf-style format string (e.g., `"%.8g"`).
    When set, overrides `:digits` and `:exponential`. A format that
    cannot be applied returns an error.

  * `:show_reciprocal` - if `true`, append a reciprocal conversion line
    (e.g., `/ 0.3048`). Defaults to `false`. The command line sets it
    for a conversion in the `:default` format unless `--strict` or
    `--one-line` is given.

  ### Returns

  * `{:ok, formatted_string}` on success.

  * `{:error, reason}` on failure.

  ### Examples

      iex> {:ok, unit} = Localize.Unit.new(9.84252, "foot")
      iex> Unity.Formatter.format(unit)
      {:ok, "9.84252 feet"}

  """
  @spec format(Unity.Interpreter.result(), options()) :: {:ok, String.t()} | {:error, String.t()}
  def format(result, options \\ [])

  def format(_result, options) when not is_list(options) do
    {:error, "options must be a keyword list, got: #{inspect(options)}"}
  end

  def format({:decomposed, parts}, options) when is_list(parts) do
    locale_options = build_locale_options(options)

    results =
      Enum.reduce_while(parts, {:ok, []}, fn unit, {:ok, acc} ->
        case Localize.Unit.to_string(unit, locale_options) do
          {:ok, str} -> {:cont, {:ok, [str | acc]}}
          {:error, exception} -> {:halt, {:error, Exception.message(exception)}}
        end
      end)

    case results do
      {:ok, strings} -> {:ok, Enum.join(Enum.reverse(strings), ", ")}
      {:error, _} = error -> error
    end
  end

  def format(%Localize.Unit{} = unit, options) do
    format_mode = Keyword.get(options, :format, :default)

    with {:ok, main_line} <- format_unit(format_mode, unit, options) do
      append_reciprocal(main_line, unit.value, options)
    end
  end

  def format(number, options) when is_number(number) do
    format_raw_number(number, options)
  end

  def format(%DateTime{} = dt, _options) do
    {:ok, DateTime.to_iso8601(dt)}
  end

  def format(%Date{} = date, _options) do
    {:ok, Date.to_iso8601(date)}
  end

  def format(true, _options) do
    {:ok, "true"}
  end

  def format(false, _options) do
    {:ok, "false"}
  end

  def format(result, _options) when is_binary(result) do
    {:ok, result}
  end

  def format(result, _options) do
    {:ok, inspect(result)}
  end

  @doc """
  Formats a result value for display, raising on failure.

  ### Arguments

  * `result` is any value `Unity.Interpreter.eval/2` returns.

  * `options` is a keyword list of formatting options.

  ### Options

  The options are those of `format/2`.

  ### Returns

  * the formatted string.

  ### Raises

  * `ArgumentError` when `format/2` returns an error.

  ### Examples

      iex> {:ok, unit} = Localize.Unit.new(9.84252, "foot")
      iex> Unity.Formatter.format!(unit)
      "9.84252 feet"

  """
  @spec format!(Unity.Interpreter.result(), options()) :: String.t()
  def format!(result, options \\ []) do
    case format(result, options) do
      {:ok, string} -> string
      {:error, reason} -> raise ArgumentError, reason
    end
  end

  # ── Private ──

  defp format_unit(:terse, unit, options) do
    format_terse(unit, options)
  end

  defp format_unit(:verbose, unit, options) do
    format_verbose(unit, Keyword.get(options, :input), build_locale_options(options))
  end

  defp format_unit(:default, unit, options) do
    format_default(unit, build_locale_options(options))
  end

  defp format_unit(format_mode, _unit, _options) do
    {:error, "unknown format: #{inspect(format_mode)}, expected :default, :verbose or :terse"}
  end

  # The reciprocal line, `/ 0.3048`, when `:show_reciprocal` is set and
  # the value has a reciprocal.
  defp append_reciprocal(main_line, value, options) do
    if Keyword.get(options, :show_reciprocal, false) and is_number(value) and value != 0 do
      with {:ok, reciprocal} <- format_raw_number(1.0 / value, options) do
        {:ok, main_line <> "\n\t/ #{reciprocal}"}
      end
    else
      {:ok, main_line}
    end
  end

  defp build_locale_options(options) do
    digits = Keyword.get(options, :digits, @default_max_fractional_digits)
    locale = Keyword.get(options, :locale)

    if is_nil(locale) do
      [max_fractional_digits: digits]
    else
      [locale: locale, max_fractional_digits: digits]
    end
  end

  defp format_default(unit, locale_options) do
    case Localize.Unit.to_string(unit, locale_options) do
      {:ok, string} -> {:ok, string}
      {:error, exception} -> {:error, Exception.message(exception)}
    end
  end

  defp format_terse(%Localize.Unit{value: value}, options) do
    format_raw_number(value, options)
  end

  defp format_verbose(unit, input, locale_options) do
    case Localize.Unit.to_string(unit, locale_options) do
      {:ok, string} ->
        prefix =
          if input do
            "#{input} = "
          else
            ""
          end

        {:ok, prefix <> string}

      {:error, exception} ->
        {:error, Exception.message(exception)}
    end
  end

  # Formats a raw number, respecting :output_format, :exponential, and :digits.
  #
  # Uses Localize.Number.to_string for all standard formatting. The only
  # exception is --output-format which accepts an Erlang :io_lib.format
  # string as a power-user escape hatch for exact numeric control.
  defp format_raw_number(number, options) when is_number(number) do
    cond do
      output_format = Keyword.get(options, :output_format) ->
        format_with_io_lib(output_format, number)

      Keyword.get(options, :exponential, false) ->
        locale_options = build_locale_options(options) ++ [format: :scientific]

        case Localize.Number.to_string(number, locale_options) do
          {:ok, string} -> {:ok, string}
          {:error, exception} -> {:error, Exception.message(exception)}
        end

      true ->
        locale_options = build_locale_options(options)

        case Localize.Number.to_string(number, locale_options) do
          {:ok, string} -> {:ok, string}
          {:error, exception} -> {:error, Exception.message(exception)}
        end
    end
  end

  defp format_raw_number(number, _options) do
    {:ok, to_string(number)}
  end

  # `:io_lib.format/2` raises on a format it cannot apply (`%d` given a
  # float, an unknown directive) and has no other API, so this is the one
  # place its error becomes an error tuple.
  defp format_with_io_lib(output_format, number) when is_binary(output_format) do
    formatted = :io_lib.format(printf_to_erlang(output_format), [number / 1])
    {:ok, IO.chardata_to_string(formatted)}
  rescue
    ArgumentError -> {:error, "invalid output format: #{inspect(output_format)}"}
  end

  defp format_with_io_lib(output_format, _number) do
    {:error, "invalid output format: #{inspect(output_format)}"}
  end

  # Converts a printf-style format string (e.g., "%.8g") to an Erlang
  # :io_lib.format string (e.g., ~c"~.8g"). Only used by --output-format.
  defp printf_to_erlang(format) do
    format
    |> String.replace("%", "~")
    |> String.to_charlist()
  end
end
