defmodule UnityTest do
  use ExUnit.Case

  doctest Unity
  doctest Unity.Parser
  doctest Unity.Aliases
  doctest Unity.Formatter
  doctest Unity.Error
  doctest Unity.Interpreter
  doctest Unity.CLI
  doctest Unity.GnuUnitsImporter.Parser
  doctest Unity.GnuUnitsImporter.Resolver
  doctest Unity.GnuUnitsImporter.Registrar, only: [constants: 1, to_definition_list: 1]
end
