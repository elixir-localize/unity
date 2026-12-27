defmodule Unity.FormatterTest do
  use ExUnit.Case, async: true

  alias Unity.Formatter

  setup do
    {:ok, unit} = Localize.Unit.new(3, "meter")
    %{unit: unit}
  end

  describe "options it cannot apply return an error" do
    test "an output format that does not fit the value", %{unit: unit} do
      assert {:error, message} = Formatter.format(1.5, output_format: "%d")
      assert message =~ "invalid output format"

      assert {:error, _message} = Formatter.format(1.5, output_format: "%q")
      assert {:error, _message} = Formatter.format(1.5, output_format: :not_a_string)

      assert {:error, _message} =
               Formatter.format(unit, show_reciprocal: true, output_format: "%d")
    end

    test "an unknown format", %{unit: unit} do
      assert {:error, message} = Formatter.format(unit, format: :bogus)
      assert message =~ "unknown format"
    end

    test "an invalid locale", %{unit: unit} do
      assert {:error, _message} = Formatter.format(unit, locale: "zz-bogus")
    end
  end

  describe "a list of units" do
    test "is joined as the locale writes one" do
      parts = [
        Localize.Unit.new!(5, "foot"),
        Localize.Unit.new!(10, "inch"),
        Localize.Unit.new!(2.25, "millimeter")
      ]

      for {locale, expected} <- [
            en: "5 feet, 10 inches, 2.25 millimeters",
            de: "5 Fuß, 10 Zoll und 2,25 Millimeter",
            ja: "5 フィート 10 インチ 2.25 ミリメートル"
          ] do
        assert {:ok, expected} == Formatter.format({:decomposed, parts}, locale: locale)
      end

      assert {:ok, "5 feet"} == Formatter.format({:decomposed, [hd(parts)]}, locale: :en)
    end

    test "takes the :digits option and returns an error for an unknown locale" do
      parts = [Localize.Unit.new!(5, "foot"), Localize.Unit.new!(6.929134, "inch")]

      assert {:ok, "5 feet, 6.93 inches"} ==
               Formatter.format({:decomposed, parts}, digits: 2, locale: :en)

      assert {:error, message} = Formatter.format({:decomposed, parts}, locale: "zz-bogus")
      assert is_binary(message)
    end
  end

  describe "formats" do
    test "an output format that fits the value" do
      assert {:ok, "1.50"} = Formatter.format(1.5, output_format: "%.2f")
    end

    test "the reciprocal line", %{unit: unit} do
      assert {:ok, "3 meters\n\t/ 0.333333"} = Formatter.format(unit, show_reciprocal: true)
    end

    test "terse and verbose", %{unit: unit} do
      assert {:ok, "3"} = Formatter.format(unit, format: :terse)
      assert {:ok, "3 m = 3 meters"} = Formatter.format(unit, format: :verbose, input: "3 m")
    end

    test "values that are not units or numbers" do
      assert {:ok, "true"} = Formatter.format(true)
      assert {:ok, "meter"} = Formatter.format("meter")
      assert {:ok, "2025-01-01T00:00:00Z"} = Formatter.format(~U[2025-01-01 00:00:00Z])
    end
  end
end
