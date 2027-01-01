defmodule Sample do
  @moduledoc false

  # Validation establishes every precondition of the generated pure function.
  def evaluate(%{
        "unit_price" => unit_price,
        "quantity" => quantity,
        "discount_bps" => discount_bps,
        "tax_bps" => tax_bps
      })
      when is_integer(unit_price) and unit_price >= 0 and
             is_integer(quantity) and quantity >= 0 and
             is_integer(discount_bps) and discount_bps >= 0 and discount_bps <= 10_000 and
             is_integer(tax_bps) and tax_bps >= 0 and tax_bps <= 10_000 do
    {subtotal, discount, net, tax, total} =
      DafnyElixir.M_Invoice.df_Observe(unit_price, quantity, discount_bps, tax_bps)

    %{
      "status" => "ok",
      "subtotal" => subtotal,
      "discount" => discount,
      "net" => net,
      "tax" => tax,
      "total" => total
    }
  end

  def evaluate(_input), do: %{"status" => "error", "reason" => "invalid_invoice"}
end
