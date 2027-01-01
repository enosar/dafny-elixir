defmodule LedgerCommandsElixir.MixProject do
  use Mix.Project

  def project do
    [
      app: :ledger_commands_elixir,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: ["lib"],
      test_paths: ["../test"],
      deps: []
    ]
  end
end
