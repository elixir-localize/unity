defmodule Unity.GnuUnitsImporter.Resolver do
  @moduledoc """
  Pass 2: resolves parsed GNU unit expressions into numeric factors
  and dimension maps relative to SI primitives.

  Each resolved unit becomes `{factor, dimensions}` where `dimensions`
  is a map of GNU primitive name to integer power. For example:

  * `foot` → `{0.3048, %{"m" => 1}}`
  * `newton` → `{1.0, %{"kg" => 1, "m" => 1, "s" => -2}}`

  Resolution is recursive and memoized. The definitions and the prefix
  lookup data are passed down as a context map, and the memo cache is
  threaded through every step as an argument and a return value, so a
  resolution keeps no state outside its own call.

  """

  @type dimensions :: %{String.t() => integer()}
  @type resolved :: {float(), dimensions()}

  # The definitions and the prefix lookup data, fixed for one resolution.
  @typep context :: %{
           primitives: map(),
           prefixes: map(),
           definitions: map(),
           aliases: map(),
           sorted_prefixes: [String.t()],
           known_bases: MapSet.t(String.t())
         }

  # A name is `:resolving` while its own definition is being evaluated, so
  # a cycle ends in `:error` rather than recursing.
  @typep cache :: %{String.t() => {:ok, resolved()} | :error | :resolving}
  @typep result :: {{:ok, resolved()} | :error, cache()}

  @max_depth 30

  @doc """
  Resolves all definitions in the parsed data to `{factor, dimensions}` pairs.

  A definition that cannot be reduced to a number times the primitives
  is left out.

  ### Arguments

  * `parsed` is the map `Unity.GnuUnitsImporter.Parser.parse_content/1`
    returns.

  ### Returns

  * `{:ok, resolved}` where `resolved` maps each name to its factor and
    a map of primitive names to their powers.

  ### Examples

      iex> parsed = Unity.GnuUnitsImporter.Parser.parse_content("m !\\nfoot 0.3048 m\\ndozen 12\\n")
      iex> Unity.GnuUnitsImporter.Resolver.resolve_all(parsed)
      {:ok, %{"dozen" => {12.0, %{}}, "foot" => {0.3048, %{"m" => 1}}}}

  """
  @spec resolve_all(Unity.GnuUnitsImporter.Parser.parsed()) :: {:ok, %{String.t() => resolved()}}
  def resolve_all(parsed) do
    context = build_context(parsed)
    all_names = Map.keys(parsed.definitions) ++ Map.keys(parsed.aliases)

    {resolved, _cache} =
      Enum.reduce(all_names, {%{}, %{}}, fn name, {acc, cache} ->
        resolve_top_level(name, context, acc, cache)
      end)

    {:ok, resolved}
  end

  # The prefixes are sorted longest first, and the known base names are a
  # set, so a prefixed name's remainder is checked in constant time.
  defp build_context(parsed) do
    sorted_prefixes =
      parsed.prefixes
      |> Map.keys()
      |> Enum.sort_by(&(-byte_size(&1)))

    known_bases =
      MapSet.new(
        Map.keys(parsed.primitives) ++ Map.keys(parsed.definitions) ++ Map.keys(parsed.aliases)
      )

    %{
      primitives: parsed.primitives,
      prefixes: parsed.prefixes,
      definitions: parsed.definitions,
      aliases: parsed.aliases,
      sorted_prefixes: sorted_prefixes,
      known_bases: known_bases
    }
  end

  # A definition whose arithmetic overflows a float raises
  # `ArithmeticError` and is skipped. The cache keeps no entry from the
  # failed resolution: each name on its path raises again if it is reached.
  defp resolve_top_level(name, context, acc, cache) do
    case resolve(name, 0, context, cache) do
      {{:ok, value}, cache} -> {Map.put(acc, name, value), cache}
      {:error, cache} -> {acc, cache}
    end
  rescue
    ArithmeticError -> {acc, cache}
  end

  # ── Resolution with memoization ──

  @spec resolve(String.t(), non_neg_integer(), context(), cache()) :: result()
  defp resolve(_name, depth, _context, cache) when depth > @max_depth do
    {:error, cache}
  end

  defp resolve(name, depth, context, cache) do
    case Map.get(cache, name) do
      :resolving -> {:error, cache}
      {:ok, _} = hit -> {hit, cache}
      :error -> {:error, cache}
      nil -> resolve_uncached(name, depth, context, cache)
    end
  end

  defp resolve_uncached(name, depth, context, cache) do
    resolving = Map.put(cache, name, :resolving)
    {result, cache} = resolve_definition(name, depth, context, resolving)
    {result, Map.put(cache, name, result)}
  end

  defp resolve_definition(name, depth, context, cache) do
    cond do
      Map.has_key?(context.primitives, name) ->
        {{:ok, {1.0, %{name => 1}}}, cache}

      target = Map.get(context.aliases, name) ->
        resolve(target, depth + 1, context, cache)

      expr = Map.get(context.definitions, name) ->
        eval_expression(expr, depth + 1, context, cache)

      expr = Map.get(context.prefixes, name) ->
        eval_expression(expr, depth + 1, context, cache)

      true ->
        try_prefix_expansion(name, depth, context, cache)
    end
  end

  # ── Expression evaluation ──

  defp eval_expression(expr, depth, context, cache) do
    eval_token_list(tokenize(expr), depth, context, cache)
  end

  # A value is a sum of terms (`5 ft + 7 in`, `26 miles + 385 yards`), each
  # term a quotient of products. `+` and `-` bind loosest, so the tokens are
  # split at them outside parentheses first; the terms must share their
  # dimensions, or the definition is refused.
  defp eval_token_list(tokens, depth, context, cache) do
    case split_on_sum(tokens) do
      [] -> eval_quotient([], depth, context, cache)
      [{1, term}] -> eval_quotient(term, depth, context, cache)
      terms -> eval_sum(terms, depth, context, cache)
    end
  end

  defp eval_sum(terms, depth, context, cache) do
    Enum.reduce_while(terms, {{:ok, nil}, cache}, fn {sign, tokens}, {{:ok, acc}, cache} ->
      tokens
      |> eval_quotient(depth, context, cache)
      |> sum_term(sign, acc)
    end)
  end

  defp sum_term({{:ok, {factor, dims}}, cache}, sign, acc) do
    case add_term(acc, sign * factor, dims) do
      {:ok, _sum} = sum -> {:cont, {sum, cache}}
      :error -> {:halt, {:error, cache}}
    end
  end

  defp sum_term({:error, _cache} = error, _sign, _acc) do
    {:halt, error}
  end

  defp add_term(nil, factor, dims) do
    {:ok, {factor, dims}}
  end

  defp add_term({acc_factor, dims}, factor, dims) do
    {:ok, {acc_factor + factor, dims}}
  end

  defp add_term(_acc, _factor, _dims) do
    :error
  end

  defp eval_quotient(tokens, depth, context, cache) do
    case split_on_slash(tokens) do
      {num_tokens, []} ->
        eval_product(num_tokens, depth, context, cache)

      {num_tokens, den_tokens} ->
        num_tokens
        |> eval_product(depth, context, cache)
        |> divide_by(den_tokens, depth, context)
    end
  end

  defp divide_by({{:ok, {nf, nd}}, cache}, den_tokens, depth, context) do
    case eval_product(den_tokens, depth, context, cache) do
      {{:ok, {df, dd}}, cache} ->
        {{:ok, {nf / max(df, 1.0e-300), merge_dims(nd, negate_dims(dd))}}, cache}

      {:error, _cache} = error ->
        error
    end
  end

  defp divide_by({:error, _cache} = error, _den_tokens, _depth, _context) do
    error
  end

  defp eval_product([], _depth, _context, cache) do
    {{:ok, {1.0, %{}}}, cache}
  end

  defp eval_product(tokens, depth, context, cache) do
    consume_product(tokens, {1.0, %{}}, depth, context, cache)
  end

  defp consume_product([], product, _depth, _context, cache) do
    {{:ok, product}, cache}
  end

  defp consume_product([:star | rest], product, depth, context, cache) do
    consume_product(rest, product, depth, context, cache)
  end

  defp consume_product([:lparen | rest], product, depth, context, cache) do
    {inner, remaining} = extract_parens(rest, [], 1)

    inner
    |> eval_token_list(depth, context, cache)
    |> continue_product(remaining, product, depth, context)
  end

  defp consume_product([{:number, n} | rest], {factor, dims}, depth, context, cache) do
    {n2, d2, remaining} = maybe_power(rest, n, %{})
    consume_product(remaining, {factor * n2, merge_dims(dims, d2)}, depth, context, cache)
  end

  defp consume_product([{:identifier, name} | rest], product, depth, context, cache) do
    name
    |> resolve(depth, context, cache)
    |> continue_product(rest, product, depth, context)
  end

  defp consume_product([_ | rest], product, depth, context, cache) do
    consume_product(rest, product, depth, context, cache)
  end

  # Multiplies a resolved term, raised to any `^N` that follows it, into the
  # product and goes on with the remaining tokens.
  defp continue_product({{:ok, {f, d}}, cache}, remaining, {factor, dims}, depth, context) do
    {f2, d2, remaining} = maybe_power(remaining, f, d)
    consume_product(remaining, {factor * f2, merge_dims(dims, d2)}, depth, context, cache)
  end

  defp continue_product({:error, _cache} = error, _remaining, _product, _depth, _context) do
    error
  end

  # Handle ^N or ^-N after a term
  defp maybe_power([:caret, {:number, n} | rest], factor, dims) do
    exp = trunc(n)
    {pow(factor, exp), pow_dims(dims, exp), rest}
  end

  defp maybe_power([:caret, {:identifier, "-"}, {:number, n} | rest], factor, dims) do
    exp = -trunc(n)
    {pow(factor, exp), pow_dims(dims, exp), rest}
  end

  defp maybe_power(rest, factor, dims) do
    {factor, dims, rest}
  end

  defp pow(base, exp) when exp >= 0 do
    :math.pow(base, exp)
  end

  defp pow(base, exp) do
    :math.pow(base, exp)
  end

  defp pow_dims(dims, exp) do
    Map.new(dims, fn {k, v} -> {k, v * exp} end)
  end

  # ── Prefix expansion ──

  defp try_prefix_expansion(name, depth, context, cache) do
    split =
      Enum.find_value(
        context.sorted_prefixes,
        &split_known_prefix(name, &1, context.known_bases)
      )

    case split do
      {prefix, remainder} ->
        context.prefixes
        |> Map.fetch!(prefix)
        |> eval_expression(depth + 1, context, cache)
        |> apply_prefix(remainder, depth, context)

      nil ->
        {:error, cache}
    end
  end

  defp apply_prefix({{:ok, {pf, _pd}}, cache}, remainder, depth, context) do
    case resolve(remainder, depth + 1, context, cache) do
      {{:ok, {bf, bd}}, cache} -> {{:ok, {pf * bf, bd}}, cache}
      {:error, _cache} = error -> error
    end
  end

  defp apply_prefix({:error, _cache} = error, _remainder, _depth, _context) do
    error
  end

  # Returns `{prefix, remainder}` when `name` starts with `prefix` and the
  # remainder is a known base unit, otherwise `nil` so `find_value` continues.
  defp split_known_prefix(name, prefix, known_bases) do
    if String.starts_with?(name, prefix) and byte_size(name) > byte_size(prefix) do
      remainder = binary_part(name, byte_size(prefix), byte_size(name) - byte_size(prefix))

      if MapSet.member?(known_bases, remainder) do
        {prefix, remainder}
      end
    end
  end

  # ── Helpers ──

  # Splits at `+` and `-` outside parentheses into `{sign, term_tokens}`
  # pairs. A sign with no term before it is unary and signs the next term.
  defp split_on_sum(tokens) do
    do_split_sum(tokens, [], 1, [], 0)
  end

  defp do_split_sum([], [], _sign, terms, _depth) do
    Enum.reverse(terms)
  end

  defp do_split_sum([], acc, sign, terms, _depth) do
    Enum.reverse([{sign, Enum.reverse(acc)} | terms])
  end

  defp do_split_sum([:plus | rest], [], _sign, terms, 0) do
    do_split_sum(rest, [], 1, terms, 0)
  end

  defp do_split_sum([:minus | rest], [], _sign, terms, 0) do
    do_split_sum(rest, [], -1, terms, 0)
  end

  defp do_split_sum([:plus | rest], acc, sign, terms, 0) do
    do_split_sum(rest, [], 1, [{sign, Enum.reverse(acc)} | terms], 0)
  end

  defp do_split_sum([:minus | rest], acc, sign, terms, 0) do
    do_split_sum(rest, [], -1, [{sign, Enum.reverse(acc)} | terms], 0)
  end

  defp do_split_sum([:lparen | rest], acc, sign, terms, depth) do
    do_split_sum(rest, [:lparen | acc], sign, terms, depth + 1)
  end

  defp do_split_sum([:rparen | rest], acc, sign, terms, depth) do
    do_split_sum(rest, [:rparen | acc], sign, terms, depth - 1)
  end

  defp do_split_sum([token | rest], acc, sign, terms, depth) do
    do_split_sum(rest, [token | acc], sign, terms, depth)
  end

  defp split_on_slash(tokens) do
    do_split_slash(tokens, [], 0)
  end

  defp do_split_slash([], acc, _) do
    {Enum.reverse(acc), []}
  end

  defp do_split_slash([:lparen | r], acc, d) do
    do_split_slash(r, [:lparen | acc], d + 1)
  end

  defp do_split_slash([:rparen | r], acc, d) do
    do_split_slash(r, [:rparen | acc], d - 1)
  end

  defp do_split_slash([:slash | r], acc, 0) do
    {Enum.reverse(acc), r}
  end

  defp do_split_slash([t | r], acc, d) do
    do_split_slash(r, [t | acc], d)
  end

  defp extract_parens([], acc, _) do
    {Enum.reverse(acc), []}
  end

  defp extract_parens([:rparen | r], acc, 1) do
    {Enum.reverse(acc), r}
  end

  defp extract_parens([:rparen | r], acc, d) do
    extract_parens(r, [:rparen | acc], d - 1)
  end

  defp extract_parens([:lparen | r], acc, d) do
    extract_parens(r, [:lparen | acc], d + 1)
  end

  defp extract_parens([t | r], acc, d) do
    extract_parens(r, [t | acc], d)
  end

  defp merge_dims(a, b) do
    Map.merge(a, b, fn _k, v1, v2 -> v1 + v2 end)
    |> Enum.reject(fn {_k, v} -> v == 0 end)
    |> Map.new()
  end

  defp negate_dims(dims) do
    Map.new(dims, fn {k, v} -> {k, -v} end)
  end

  # ── Tokenizer ──

  defp tokenize(expr) do
    expr
    |> String.trim()
    |> do_tokenize([])
    |> Enum.reverse()
  end

  defp do_tokenize("", acc) do
    acc
  end

  defp do_tokenize(<<c, r::binary>>, acc) when c in [?\s, ?\t] do
    do_tokenize(String.trim_leading(r), acc)
  end

  defp do_tokenize("(" <> r, acc) do
    do_tokenize(r, [:lparen | acc])
  end

  defp do_tokenize(")" <> r, acc) do
    do_tokenize(r, [:rparen | acc])
  end

  defp do_tokenize("/" <> r, acc) do
    do_tokenize(r, [:slash | acc])
  end

  defp do_tokenize("*" <> r, acc) do
    do_tokenize(r, [:star | acc])
  end

  defp do_tokenize("^" <> r, acc) do
    do_tokenize(r, [:caret | acc])
  end

  defp do_tokenize(<<c, _::binary>> = input, acc) when c in ?0..?9 or c == ?. do
    {number, rest} = consume_number(input)
    do_tokenize(rest, [{:number, number} | acc])
  end

  defp do_tokenize("+" <> rest, acc) do
    do_tokenize(rest, [:plus | acc])
  end

  # After `^` a `-` is the exponent's sign, as `maybe_power/3` reads it.
  defp do_tokenize("-" <> rest, [:caret | _] = acc) when rest != "" do
    <<c, _::binary>> = rest

    if c in ?0..?9 do
      {number, rest} = consume_number(rest)
      do_tokenize(rest, [{:number, -number} | acc])
    else
      do_tokenize(rest, [{:identifier, "-"} | acc])
    end
  end

  # After a value a `-` subtracts; elsewhere it signs the number that
  # follows it, or the next term when no number follows.
  defp do_tokenize("-" <> rest, acc) when rest != "" do
    <<c, _::binary>> = rest

    if c in ?0..?9 and not value_token?(acc) do
      {number, rest} = consume_number(rest)
      do_tokenize(rest, [{:number, -number} | acc])
    else
      do_tokenize(rest, [:minus | acc])
    end
  end

  defp do_tokenize(<<c, _::binary>> = input, acc) when c in ?a..?z or c in ?A..?Z or c == ?_ do
    {name, rest} = consume_identifier(input)
    do_tokenize(rest, [{:identifier, name} | acc])
  end

  defp do_tokenize("|" <> rest, [{:number, num} | acc]) do
    {den, rest} = consume_number(String.trim_leading(rest))

    value =
      if den != 0 do
        num / den
      else
        0.0
      end

    do_tokenize(rest, [{:number, value} | acc])
  end

  defp do_tokenize("-", acc) do
    [:minus | acc]
  end

  defp do_tokenize(<<_, rest::binary>>, acc) do
    do_tokenize(rest, acc)
  end

  # A `-` after a number, a name or a closing parenthesis is a subtraction.
  defp value_token?([{:number, _} | _]) do
    true
  end

  defp value_token?([{:identifier, _} | _]) do
    true
  end

  defp value_token?([:rparen | _]) do
    true
  end

  defp value_token?(_acc) do
    false
  end

  defp consume_number(input) do
    case Regex.run(~r/^([0-9]*\.?[0-9]+(?:[eE][+-]?[0-9]+)?)/, input) do
      [match, _] -> {parse_num(match), String.replace_prefix(input, match, "")}
      nil -> {0.0, input}
    end
  end

  defp parse_num(s) do
    case Float.parse(s) do
      {f, ""} ->
        f

      _ ->
        case Integer.parse(s) do
          {i, ""} -> i / 1
          _ -> 0.0
        end
    end
  end

  defp consume_identifier(input) do
    case Regex.run(~r/^([a-zA-Z_][a-zA-Z0-9_]*)/, input) do
      [match, _] -> {match, String.replace_prefix(input, match, "")}
      nil -> {"", input}
    end
  end
end
