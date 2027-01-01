defmodule Sample do
  @moduledoc false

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
    subtotal = unit_price * quantity
    discount = div(subtotal * discount_bps, 10_000)
    net = subtotal - discount
    tax = div(net * tax_bps, 10_000)

    %{
      "status" => "ok",
      "subtotal" => subtotal,
      "discount" => discount,
      "net" => net,
      "tax" => tax,
      "total" => net + tax
    }
  end

  def evaluate(_input), do: %{"status" => "error", "reason" => "invalid_invoice"}
end
