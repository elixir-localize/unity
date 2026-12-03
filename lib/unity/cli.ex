defmodule Unity.CLI do
  @moduledoc """
  Command-line entry point for the units calculator.

  Supports both interactive (REPL) mode and single-expression evaluation.
  Can be built as an escript via `mix escript.build`.

  ## Usage

      # Interactive mode
      unity

      # Single expression
      unity "3 meters to feet"

      # Two-argument conversion (GNU units style)
      unity "3 meters" "feet"

      # With options
      unity -v "1 gallon" "liters"
      unity -t "100 celsius" "fahrenheit"
      unity --locale de "1234.5 meter to kilometer"

  """

  @version Mix.Project.config()[:version]

  @doc """
  Runs the `unity` escript with its command-line arguments.

  Evaluates an expression given as arguments, reads expressions from
  standard input when it is not a terminal, or starts the interactive
  session. An error ends the escript with a non-zero exit status.

  ### Arguments

  * `args` is the list of command-line arguments. `--help` describes
    the options.

  ### Returns

  * `:ok` once the output is written.

  ### Examples

      iex> ExUnit.CaptureIO.capture_io(fn -> Unity.CLI.main(["-1", "10 miles", "km"]) end)
      "16.09344 kilometers\\n"

  """
  @spec main([String.t()]) :: :ok
  def main(args) do
    {options, positional, _invalid} = parse_args(args)

    # Load custom unit files before any evaluation
    load_custom_unit_files(options)

    # Configure color output
    if options[:no_color] do
      Application.put_env(:unity, :no_color, true)
    end

    dispatch(options, positional)
  end

  # `-1` is GNU units' short form of `--one-line`, but `OptionParser` reads
  # any `-<digit>` as a negative number, so it is renamed before parsing.
  # `--list` takes an optional category, which `OptionParser` cannot
  # express: given alone it comes back as invalid, and means every category.
  defp parse_args(args) do
    args =
      Enum.map(args, fn
        "-1" -> "--one-line"
        arg -> arg
      end)

    {options, positional, invalid} = parse_options(args)

    if {"--list", nil} in invalid do
      {Keyword.put(options, :list, ""), positional, List.delete(invalid, {"--list", nil})}
    else
      {options, positional, invalid}
    end
  end

  defp parse_options(args) do
    OptionParser.parse(args,
      aliases: [
        v: :verbose,
        t: :terse,
        q: :quiet,
        h: :help,
        d: :digits,
        e: :exponential,
        o: :output_format,
        s: :strict,
        f: :file
      ],
      switches: [
        verbose: :boolean,
        terse: :boolean,
        quiet: :boolean,
        strict: :boolean,
        exponential: :boolean,
        one_line: :boolean,
        no_color: :boolean,
        locale: :string,
        digits: :integer,
        output_format: :string,
        file: :keep,
        conformable: :string,
        list: :string,
        version: :boolean,
        help: :boolean
      ]
    )
  end

  defp dispatch(options, positional) do
    cond do
      options[:version] ->
        IO.puts("Unity v#{@version}")

      options[:help] ->
        print_usage()

      options[:conformable] ->
        show_conformable(options[:conformable])

      Keyword.has_key?(options, :list) ->
        show_list(options[:list] || "")

      match?([_ | _], positional) ->
        run_expression(positional, options)

      not Unity.Repl.terminal?() ->
        run_stdin(options)

      true ->
        start_repl(options)
    end
  end

  # A crashed session has already been reported by the Erlang shell.
  defp start_repl(options) do
    case Unity.Repl.start(build_repl_options(options)) do
      :ok -> :ok
      {:error, _reason} -> error_exit("the interactive session ended unexpectedly")
    end
  end

  defp run_stdin(options) do
    if locale = options[:locale] do
      Localize.put_locale(locale)
    end

    format_options = build_format_options(options, nil)

    IO.stream(:stdio, :line)
    |> Enum.each(&evaluate_stdin_line(&1, format_options))
  end

  defp evaluate_stdin_line(line, format_options) do
    expression = String.trim(line)

    if expression != "" do
      expr_options = Keyword.put(format_options, :input, expression)

      case Unity.eval(expression) do
        {:ok, result, _env} -> print_result(result, expr_options)
        {:error, message} -> IO.puts(:stderr, Unity.Error.format(message))
      end
    end
  end

  defp print_result(result, expr_options) do
    case Unity.Formatter.format(result, expr_options) do
      {:ok, formatted} -> IO.puts(formatted)
      {:error, reason} -> IO.puts(:stderr, Unity.Error.format(reason))
    end
  end

  defp run_expression(positional, options) do
    if locale = options[:locale] do
      Localize.put_locale(locale)
    end

    expression = expression_from(positional)
    format_options = build_format_options(options, expression)

    case Unity.eval(expression) do
      {:ok, result, _env} -> print_result_or_exit(result, format_options)
      {:error, message} -> error_exit(message)
    end
  end

  defp expression_from(positional) do
    case positional do
      # "units - feet" reads from stdin for the source
      ["-", target] ->
        "#{read_source()} to #{target}"

      [expr] ->
        expr

      [from, to] ->
        "#{from} to #{to}"

      _ ->
        Enum.join(positional, " ")
    end
  end

  defp read_source do
    case IO.read(:stdio, :eof) do
      source when is_binary(source) -> String.trim(source)
      _eof_or_error -> ""
    end
  end

  defp print_result_or_exit(result, format_options) do
    case Unity.Formatter.format(result, format_options) do
      {:ok, formatted} -> IO.puts(formatted)
      {:error, reason} -> error_exit(reason)
    end
  end

  defp build_format_options(options, input) do
    format = format_from_options(options)

    # Reciprocal line: shown by default for :default format, suppressed by
    # --strict or --one-line. A boolean switch is absent from the parsed
    # options unless it was given, and `not/1` takes only booleans.
    show_reciprocal =
      format == :default and not Keyword.get(options, :strict, false) and
        not Keyword.get(options, :one_line, false)

    given_options =
      Enum.reject(
        [
          input: input,
          locale: options[:locale],
          digits: options[:digits],
          exponential: options[:exponential],
          output_format: options[:output_format]
        ],
        fn {_key, value} -> is_nil(value) or value == false end
      )

    [{:show_reciprocal, show_reciprocal}, {:format, format} | given_options]
  end

  defp show_conformable(unit_name) do
    case Unity.Aliases.resolve(unit_name) do
      {:ok, cldr_name} ->
        case Localize.Unit.unit_category(cldr_name) do
          {:ok, category} ->
            by_category = Localize.Unit.known_units_by_category()
            units = Map.get(by_category, category, [])
            IO.puts(Enum.join(Enum.sort(units), ", "))

          {:error, exception} ->
            error_exit(Exception.message(exception))
        end

      {:error, :unknown_unit} ->
        error_exit("unknown unit: #{inspect(unit_name)}")
    end
  end

  defp show_list("") do
    categories =
      Localize.Unit.known_categories()
      |> Enum.sort()

    IO.puts(Enum.join(categories, ", "))
  end

  defp show_list(category) do
    by_category = Localize.Unit.known_units_by_category()

    case Map.fetch(by_category, category) do
      :error -> error_exit("unknown category: #{inspect(category)}")
      {:ok, units} -> IO.puts(Enum.join(Enum.sort(units), ", "))
    end
  end

  defp load_custom_unit_files(options) do
    options
    |> Keyword.get_values(:file)
    |> Enum.each(fn path ->
      case Localize.Unit.load_custom_units(path) do
        {:ok, count} ->
          IO.puts(:stderr, "Loaded #{count} custom unit(s) from #{path}")

        {:error, reason} ->
          IO.puts(:stderr, Unity.Error.format("cannot load #{path}: #{reason}"))
      end
    end)
  end

  defp format_from_options(options) do
    cond do
      options[:verbose] -> :verbose
      options[:terse] -> :terse
      true -> :default
    end
  end

  defp build_repl_options(options) do
    repl_options = []

    repl_options =
      if options[:quiet] do
        [{:quiet, true} | repl_options]
      else
        repl_options
      end

    repl_options =
      if options[:locale] do
        [{:locale, options[:locale]} | repl_options]
      else
        repl_options
      end

    repl_options
  end

  @spec error_exit(String.t()) :: no_return()
  defp error_exit(message) do
    IO.puts(:stderr, Unity.Error.format(message))
    System.halt(1)
  end

  defp print_usage do
    IO.puts("""
    Usage: unity [options] [expression] [target]

    Options:
      -v, --verbose          Show "from = to" format
      -t, --terse            Bare numeric result only
      -q, --quiet            Suppress REPL prompts
      -s, --strict           Suppress reciprocal conversions
      -1, --one-line         Forward conversion only (no reciprocal)
      -d, --digits <n>       Maximum fractional digits (default: 6)
      -e, --exponential      Scientific notation output
      -o, --output-format <fmt>  Printf-style format (e.g., "%.8g")
      -f, --file <path>      Load custom unit definitions (.exs file)
      --no-color             Disable ANSI color output (also: NO_COLOR env var)
      --locale <id>          Set formatting locale
      --conformable <unit>   List conformable units
      --list [category]      List known units or categories
      --version              Print version
      -h, --help             Print this help

    Examples:
      unity                          Start interactive mode
      unity "3 meters to feet"       Single conversion
      unity "3 meters" "feet"        Two-argument conversion
      unity -v "1 gallon" "liters"   Verbose output
      unity -t "100 celsius" "fahrenheit"   Numeric only
      unity -d 10 "3 meters" "feet"  High precision
      unity -e "1 light-year" "km"   Scientific notation
    """)
  end
end
