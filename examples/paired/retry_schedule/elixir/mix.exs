defmodule RetryScheduleElixir.MixProject do
  use Mix.Project

  def project do
    [
      app: :retry_schedule_elixir,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: ["lib"],
      test_paths: ["../test"],
      deps: []
    ]
  end
end
