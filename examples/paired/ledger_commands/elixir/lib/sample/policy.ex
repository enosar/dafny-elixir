defmodule Sample.Policy do
  def apply_command({balance, _frozen}, %{"op" => "freeze"}) do
    {{balance, true}, true, "ok"}
  end

  def apply_command({balance, _frozen}, %{"op" => "unfreeze"}) do
    {{balance, false}, true, "ok"}
  end

  def apply_command({balance, true}, %{"op" => op}) when op in ["credit", "debit"] do
    {{balance, true}, false, "frozen"}
  end

  def apply_command({balance, false}, %{"op" => "credit", "amount" => amount}) do
    {{balance + amount, false}, true, "ok"}
  end

  def apply_command({balance, false}, %{"op" => "debit", "amount" => amount}) do
    if amount <= balance do
      {{balance - amount, false}, true, "ok"}
    else
      {{balance, false}, false, "insufficient"}
    end
  end
end
