defmodule InventoryReservationDafny.MixProject do
  use Mix.Project

  def project do
    [
      app: :inventory_reservation_dafny,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: ["lib", "generated"],
      test_paths: ["../test"],
      deps: []
    ]
  end
end
