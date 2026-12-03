defmodule Unity.Repl do
  @moduledoc """
  Interactive REPL (Read-Eval-Print Loop) for the units calculator.

  Supports expression evaluation, variable bindings with `let`, chained
  conversions with `_` (previous result), and special commands like
  `help`, `list`, `search`, `conformable`, `info`, `locale`, and `quit`.

  """

  @version Mix.Project.config()[:version]
  @shell_history_dir "~/.unity_history"

  # The REPL help text, rendered as markdown by `print_help/0`.
  @help_md """
  ## Expression syntax

  | Syntax | Description |
  |---|---|
  | `3 meters to feet` | Convert between units |
  | `60 mph + 10 km/h` | Add compatible units |
  | `100 kg * 9.8 m/s^2` | Multiply units (also `**`) |
  | `1\\|3 cup` | Rational numbers |
  | `0xFF`, `0o77`, `0b1010` | Hex, octal, binary literals |
  | `1_000_000` | Underscore digit separators |
  | `let x = 42 km` | Variable binding |
  | `_`, `_ to feet` | Previous result |

  ## Functions

  - **Unit:** `sqrt`, `cbrt`, `abs`, `round`, `ceil`, `floor`
  - **Trig:** `sin`, `cos`, `tan`, `asin`, `acos`, `atan`
  - **Hyperbolic:** `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`
  - **Log:** `ln`, `log`, `log2`, `exp`, `factorial`, `gamma`
  - **Two-arg:** `atan2`, `hypot`, `gcd`, `lcm`, `min`, `max`, `mod`
  - **Date/time:** `now()`, `today()`, `datetime("...")`, `unixtime(n)`, `timestamp(dt)`
  - **Introspection:** `unit_of(expr)`, `value_of(expr)`, `is_dimensionless(expr)`
  - **Percentages:** `increase_by(val, pct)`, `decrease_by(val, pct)`, `percentage_change(a, b)`
  - **Assertions:** `assert_eq(a, b)`, `assert_eq(a, b, tolerance)`

  ## Commands

  | Command | Description |
  |---|---|
  | `help` | Show this help |
  | `bindings` | Show current variable bindings |
  | `list [category]` | List known units |
  | `search <text>` | Search unit names containing `<text>` |
  | `conformable <unit>` | List units convertible with `<unit>` |
  | `info <unit>` | Show unit information |
  | `locale <id>` | Change display locale (e.g. `locale de`) |
  | `quit` / `exit` | Exit the REPL |
  """

  @doc """
  Starts the interactive REPL.

  The session reads expressions from the terminal until `quit` or `exit`,
  so it is started by hand rather than from code that expects a return.

  ### Arguments

  * `options` is a keyword list of options.

  ### Options

  * `:quiet` - if `true`, suppresses the welcome banner. Defaults to `false`.

  * `:locale` - initial locale for formatting. Defaults to the current
    process locale.

  * `:history_file` - path to a directory for persisting command history
    across sessions. Defaults to `"~/.unity_history"`. Set to `nil` to
    disable. Only used when the REPL bootstraps its own terminal (i.e.
    not running under IEx).

  ### Returns

  * `:ok` when the session ends.

  * `{:error, reason}` when the session's process ends abnormally.

  ### Examples

  From `iex -S mix`:

      iex> Unity.Repl.start(locale: "de", quiet: true)

  """
  @spec start(keyword()) :: :ok | {:error, term()}
  def start(options \\ []) do
    if needs_terminal_bootstrap?() do
      start_with_terminal(options)
    else
      run_repl(options)
    end
  end

  # The session runs in the shell process `:shell.start_interactive/1`
  # starts, where the Erlang shell supplies line editing, history and
  # completion. Were that process to crash, the Erlang shell would report
  # it and wait for job-control commands, so the session is monitored and a
  # crash ends the REPL with an error. An Erlang shell that is already
  # running edits lines itself.
  defp start_with_terminal(options) do
    configure_shell_history(options)

    parent = self()
    ref = make_ref()

    case :shell.start_interactive({__MODULE__, :__run_interactive__, [options, parent, ref]}) do
      :ok -> await_session(ref)
      {:error, :already_started} -> run_repl(options)
    end
  end

  defp await_session(ref) do
    receive do
      {^ref, :started, session} ->
        monitor = Process.monitor(session)

        receive do
          {^ref, :done} ->
            Process.demonitor(monitor, [:flush])
            :ok

          {:DOWN, ^monitor, :process, ^session, reason} ->
            {:error, reason}
        end
    end
  end

  # Configures the Erlang shell's built-in history to use a Unity-specific
  # directory so REPL history is persisted across sessions and kept separate
  # from the standard Erlang/IEx shell history.
  defp configure_shell_history(options) do
    history_file = Keyword.get(options, :history_file, @shell_history_dir)

    history_dir =
      if is_nil(history_file) do
        nil
      else
        resolve_history_path(history_file)
      end

    if history_dir do
      File.mkdir_p(history_dir)
      Application.put_env(:kernel, :shell_history, :enabled)
      Application.put_env(:kernel, :shell_history_path, String.to_charlist(history_dir))
    else
      Application.put_env(:kernel, :shell_history, :disabled)
    end
  end

  @doc false
  # Applied by the Erlang shell's group process, which expects the pid of
  # the process that runs the session and becomes its group leader: the
  # group is its own group leader while this runs, and a spawned process
  # inherits it. Running the session here instead would make the group
  # call itself on the first output.
  #
  # The group hands the session's exit reason to the terminal driver,
  # which announces "Shell process terminated!" for every reason but `die`
  # and `terminated` (OTP 26 to 29), so a session that ends as asked exits
  # with `terminated`.
  @spec __run_interactive__(keyword(), pid(), reference()) :: pid()
  def __run_interactive__(options, parent, ref) do
    spawn(__MODULE__, :__run_session__, [options, parent, ref])
  end

  @doc false
  # Ends by exiting, as above, which `:error_handling` would report.
  @dialyzer {:nowarn_function, __run_session__: 3}
  @spec __run_session__(keyword(), pid(), reference()) :: no_return()
  def __run_session__(options, parent, ref) do
    send(parent, {ref, :started, self()})
    configure_session()
    run_repl(options)
    send(parent, {ref, :done})
    exit(:terminated)
  end

  # The group `:shell.start_interactive/1` starts reads lines as charlists
  # until told otherwise, and the REPL reads strings.
  defp configure_session do
    :io.setopts(:standard_io, binary: true, expand_fun: &Unity.Repl.Completion.expand/1)
  end

  defp run_repl(options) do
    quiet = Keyword.get(options, :quiet, false)

    set_initial_locale(Keyword.get(options, :locale))

    unless quiet do
      banner = "**Unity v#{@version}** — type `help` for commands, `quit` to exit"
      IO.puts(Unity.Repl.Markdown.render(banner))
    end

    loop(%{})
  end

  defp set_initial_locale(nil) do
    :ok
  end

  defp set_initial_locale(locale) do
    case Localize.put_locale(locale) do
      {:ok, _language_tag} ->
        :ok

      {:error, exception} ->
        IO.puts(Unity.Repl.Color.error(Unity.Error.format(Exception.message(exception))))
    end
  end

  # Returns true when we have a real terminal but no interactive shell (iex)
  # providing line editing. In that case we need to bootstrap the Erlang
  # terminal driver via shell:start_interactive/1.
  defp needs_terminal_bootstrap? do
    not iex_running?() and terminal?()
  end

  defp iex_running? do
    # IEx is not guaranteed to be loaded at runtime, so this stays a
    # dynamic call behind the function_exported? guard.
    # credo:disable-for-lines:2 Credo.Check.Refactor.Apply
    Code.ensure_loaded?(IEx) and function_exported?(IEx, :started?, 0) and
      apply(IEx, :started?, [])
  end

  @doc false
  # Whether standard input is a terminal. An escript runs Erlang with
  # `-noshell`, where `:echo` is false even on a terminal. OTP 27 and later
  # report `:stdin`; OTP 26 reports only `:terminal`, which describes
  # standard output and is the nearest it offers.
  @spec terminal?() :: boolean()
  def terminal? do
    case :io.getopts(:standard_io) do
      options when is_list(options) ->
        Keyword.get(options, :stdin, Keyword.get(options, :terminal, false)) == true

      _other ->
        false
    end
  end

  defp loop(environment) do
    case IO.gets("> ") do
      :eof ->
        IO.puts("")
        :ok

      {:error, _reason} ->
        :ok

      input ->
        input = String.trim(input)

        case handle_input(input, environment) do
          {:continue, environment} ->
            loop(environment)

          :quit ->
            :ok
        end
    end
  end

  defp handle_input("", environment) do
    {:continue, environment}
  end

  defp handle_input(input, _environment) when input in ["quit", "exit", "q"] do
    :quit
  end

  defp handle_input("help", environment) do
    print_help()
    {:continue, environment}
  end

  defp handle_input("bindings", environment) do
    show_bindings(environment)
    {:continue, environment}
  end

  defp handle_input("list" <> rest, environment) do
    category = String.trim(rest)
    list_units(category)
    {:continue, environment}
  end

  defp handle_input("search " <> query, environment) do
    search_units(String.trim(query))
    {:continue, environment}
  end

  defp handle_input("conformable " <> unit_name, environment) do
    list_conformable(String.trim(unit_name))
    {:continue, environment}
  end

  defp handle_input("info " <> unit_name, environment) do
    show_unit_info(String.trim(unit_name))
    {:continue, environment}
  end

  defp handle_input("locale " <> locale_id, environment) do
    locale_id = String.trim(locale_id)

    case Localize.put_locale(locale_id) do
      {:ok, language_tag} ->
        IO.puts(Unity.Repl.Color.info("locale set to #{language_tag}"))

      {:error, exception} ->
        IO.puts(Unity.Repl.Color.error(Unity.Error.format(Exception.message(exception))))
    end

    {:continue, environment}
  end

  defp handle_input(input, environment) do
    case Unity.eval(input, environment) do
      {:ok, result, environment} ->
        case Unity.Formatter.format(result) do
          {:ok, formatted} ->
            IO.puts(Unity.Repl.Color.colorize_result(formatted))

          {:error, reason} ->
            IO.puts(Unity.Repl.Color.error(Unity.Error.format(reason)))
        end

        # Store the result as "_" so it can be referenced in subsequent expressions.
        # For decomposed results, store the first (largest) component.
        result_for_env =
          case result do
            {:decomposed, [first | _]} -> first
            other -> other
          end

        environment = Map.put(environment, "_", result_for_env)
        {:continue, environment}

      {:error, message} ->
        IO.puts(Unity.Repl.Color.error(Unity.Error.format(message)))
        {:continue, environment}
    end
  end

  # ── Search ──

  defp search_units(query) do
    query_down = String.downcase(query)

    # Search through aliases
    alias_matches =
      Unity.Aliases.known_aliases()
      |> Enum.filter(&String.contains?(String.downcase(&1), query_down))

    # Search through CLDR unit names
    cldr_matches =
      Unity.Aliases.all_known_names()
      |> Enum.filter(&String.contains?(&1, query_down))

    # Combine, resolve to CLDR names, deduplicate. CLDR names come first so a
    # unit is listed under its canonical name rather than under whichever alias
    # happens to match — `month` rather than its derived plural `months`.
    all_matches =
      (cldr_matches ++ alias_matches)
      |> Enum.map(fn name ->
        case Unity.Aliases.resolve(name) do
          {:ok, cldr} -> {name, cldr}
          _ -> {name, name}
        end
      end)
      |> Enum.uniq_by(fn {_name, cldr} -> cldr end)
      |> Enum.sort_by(fn {name, _cldr} -> name end)

    case all_matches do
      [] ->
        IO.puts(Unity.Repl.Color.dim("No units matching #{inspect(query)}"))

      matches ->
        items =
          Enum.map_join(matches, ", ", fn
            {name, cldr} when name == cldr -> "`#{name}`"
            {name, cldr} -> "`#{name}` *(#{cldr})*"
          end)

        IO.puts(Unity.Repl.Markdown.render(items))
    end
  end

  # ── History ──

  defp resolve_history_path(path) do
    path
    |> String.replace_leading("~", System.user_home!())
    |> Path.expand()
  end

  # ── Bindings ──

  defp show_bindings(environment) when map_size(environment) == 0 do
    IO.puts(Unity.Repl.Color.dim("No bindings set."))
  end

  defp show_bindings(environment) do
    rows =
      environment
      |> Enum.sort_by(fn {name, _} -> name end)
      |> Enum.map_join("\n", fn {name, value} ->
        formatted =
          case Unity.Formatter.format(value) do
            {:ok, str} -> str
            {:error, _} -> inspect(value)
          end

        "| `#{name}` | #{formatted} |"
      end)

    md = """
    | Name | Value |
    |---|---|
    #{rows}
    """

    IO.puts(Unity.Repl.Markdown.render(md))
  end

  defp print_help do
    IO.puts(Unity.Repl.Markdown.render(@help_md))
  end

  defp list_units("") do
    categories =
      Localize.Unit.known_categories()
      |> Enum.sort()

    md = """
    **Unit categories:** #{Enum.map_join(categories, ", ", &"`#{&1}`")}

    Use `list <category>` to see units in a category.
    """

    IO.puts(Unity.Repl.Markdown.render(md))
  end

  defp list_units(category) do
    by_category = Localize.Unit.known_units_by_category()

    case Map.fetch(by_category, category) do
      :error ->
        IO.puts(
          Unity.Repl.Color.error(Unity.Error.format("unknown category: #{inspect(category)}"))
        )

      {:ok, units} ->
        units_str =
          units
          |> Enum.sort()
          |> Enum.map_join(", ", &"`#{&1}`")

        IO.puts(Unity.Repl.Markdown.render("**#{category}:** #{units_str}"))
    end
  end

  defp list_conformable(name) do
    case Unity.Aliases.resolve(name) do
      {:ok, cldr_name} ->
        case Localize.Unit.unit_category(cldr_name) do
          {:ok, category} ->
            by_category = Localize.Unit.known_units_by_category()
            units = Map.get(by_category, category, [])

            md =
              units
              |> Enum.sort()
              |> Enum.map_join(", ", &"`#{&1}`")

            IO.puts(Unity.Repl.Markdown.render(md))

          {:error, exception} ->
            IO.puts(Unity.Repl.Color.error(Unity.Error.format(Exception.message(exception))))
        end

      {:error, :unknown_unit} ->
        suggestions = Unity.Aliases.suggest(name)

        message =
          case suggestions do
            [] ->
              "unknown unit: #{inspect(name)}"

            _ ->
              "unknown unit: #{inspect(name)}\n  Did you mean: #{Enum.map_join(suggestions, ", ", &elem(&1, 0))}?"
          end

        IO.puts(Unity.Repl.Color.error(Unity.Error.format(message)))
    end
  end

  defp show_unit_info(name) do
    case Unity.Aliases.resolve(name) do
      {:ok, cldr_name} ->
        case Localize.Unit.unit_category(cldr_name) do
          {:ok, category} ->
            IO.puts(Unity.Repl.Markdown.render(build_info_md(cldr_name, category)))

          {:error, exception} ->
            IO.puts(Unity.Repl.Color.error(Unity.Error.format(Exception.message(exception))))
        end

      {:error, :unknown_unit} ->
        IO.puts(Unity.Repl.Color.error(Unity.Error.format("unknown unit: #{inspect(name)}")))
    end
  end

  defp build_info_md(cldr_name, category) do
    aliases =
      Unity.Aliases.known_aliases()
      |> Enum.filter(fn alias_name ->
        case Unity.Aliases.resolve(alias_name) do
          {:ok, ^cldr_name} -> true
          _ -> false
        end
      end)
      |> Enum.sort()

    by_category = Localize.Unit.known_units_by_category()
    conformable = Map.get(by_category, category, []) -- [cldr_name]

    sections =
      ["## `#{cldr_name}` *(#{category})*"] ++
        aliases_section(aliases) ++ conformable_section(conformable)

    Enum.join(sections, "\n\n")
  end

  defp aliases_section([]) do
    []
  end

  defp aliases_section(aliases) do
    ["**Aliases:** #{Enum.map_join(aliases, ", ", &"`#{&1}`")}"]
  end

  defp conformable_section([]) do
    []
  end

  defp conformable_section(conformable) do
    {display, rest} =
      conformable
      |> Enum.sort()
      |> Enum.split(10)

    ["**Conformable:** #{Enum.map_join(display, ", ", &"`#{&1}`")}#{more_marker(rest)}"]
  end

  defp more_marker([]) do
    ""
  end

  defp more_marker([_ | _]) do
    ", *…*"
  end
end
