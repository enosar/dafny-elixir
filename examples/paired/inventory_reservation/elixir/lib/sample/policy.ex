defmodule Sample.Policy do
  def apply({available, reserved, shipped}, "reserve", quantity) when quantity <= available,
    do: {true, {available - quantity, reserved + quantity, shipped}}

  def apply({available, reserved, shipped}, "release", quantity) when quantity <= reserved,
    do: {true, {available + quantity, reserved - quantity, shipped}}

  def apply({available, reserved, shipped}, "ship", quantity) when quantity <= reserved,
    do: {true, {available, reserved - quantity, shipped + quantity}}

  def apply(stock, _operation, _quantity), do: {false, stock}
end
