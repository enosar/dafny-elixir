defmodule InvoiceSampleTest do
  use ExUnit.Case, async: true

  @valid %{"unit_price" => 1999, "quantity" => 3, "discount_bps" => 1250, "tax_bps" => 2000}
  @invalid %{"status" => "error", "reason" => "invalid_invoice"}

  test "prices an invoice and ignores unknown object fields" do
    assert Sample.evaluate(Map.put(@valid, "note", "ignored")) == %{
             "status" => "ok",
             "subtotal" => 5997,
             "discount" => 749,
             "net" => 5248,
             "tax" => 1049,
             "total" => 6297
           }
  end

  test "zero quantity and zero price produce zero totals" do
    expected = %{"status" => "ok", "subtotal" => 0, "discount" => 0, "net" => 0, "tax" => 0, "total" => 0}

    assert Sample.evaluate(Map.put(@valid, "quantity", 0)) == expected
    assert Sample.evaluate(Map.put(@valid, "unit_price", 0)) == expected
  end

  test "zero and full discounts retain exact boundary behavior" do
    assert Sample.evaluate(%{"unit_price" => 101, "quantity" => 1, "discount_bps" => 0, "tax_bps" => 10_000}) ==
             %{"status" => "ok", "subtotal" => 101, "discount" => 0, "net" => 101, "tax" => 101, "total" => 202}

    assert Sample.evaluate(%{"unit_price" => 101, "quantity" => 1, "discount_bps" => 10_000, "tax_bps" => 10_000}) ==
             %{"status" => "ok", "subtotal" => 101, "discount" => 101, "net" => 0, "tax" => 0, "total" => 0}
  end

  test "rounds both the discount and tax down independently" do
    assert Sample.evaluate(%{"unit_price" => 101, "quantity" => 1, "discount_bps" => 3333, "tax_bps" => 3333}) ==
             %{"status" => "ok", "subtotal" => 101, "discount" => 33, "net" => 68, "tax" => 22, "total" => 90}

    assert Sample.evaluate(%{"unit_price" => 1, "quantity" => 1, "discount_bps" => 5000, "tax_bps" => 10_000}) ==
             %{"status" => "ok", "subtotal" => 1, "discount" => 0, "net" => 1, "tax" => 1, "total" => 2}
  end

  test "retains arbitrary precision beyond unsigned 64-bit prices" do
    assert Sample.evaluate(%{
             "unit_price" => 18_446_744_073_709_551_617,
             "quantity" => 2,
             "discount_bps" => 5000,
             "tax_bps" => 10_000
           }) == %{
             "status" => "ok",
             "subtotal" => 36_893_488_147_419_103_234,
             "discount" => 18_446_744_073_709_551_617,
             "net" => 18_446_744_073_709_551_617,
             "tax" => 18_446_744_073_709_551_617,
             "total" => 36_893_488_147_419_103_234
           }
  end

  test "requires an object with all four fields" do
    for input <- [nil, true, 1, "invoice", [], %{}] do
      assert Sample.evaluate(input) == @invalid
    end

    for key <- Map.keys(@valid) do
      assert Sample.evaluate(Map.delete(@valid, key)) == @invalid
    end
  end

  test "rejects noninteger JSON values in every numeric field" do
    for key <- Map.keys(@valid), value <- [nil, true, false, 0.0, 1.5, "1", [], %{}] do
      assert Sample.evaluate(Map.put(@valid, key, value)) == @invalid
    end
  end

  test "rejects negative prices or quantities and rates outside basis-point bounds" do
    for key <- Map.keys(@valid) do
      assert Sample.evaluate(Map.put(@valid, key, -1)) == @invalid
    end

    for key <- ["discount_bps", "tax_bps"] do
      assert Sample.evaluate(Map.put(@valid, key, 10_001)) == @invalid
    end
  end
end
