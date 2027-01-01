module Invoice {
  // This proof is erased; it supplies the nonlinear bound before division.
  lemma ProductBounds(amount: nat, bps: nat)
    requires bps <= 10000
    ensures 0 <= amount * bps <= amount * 10000
  {
    assert 0 <= amount * (10000 - bps);
    assert amount * (10000 - bps) == amount * 10000 - amount * bps;
  }

  function BasisPoints(amount: nat, bps: nat): nat
    requires bps <= 10000
    ensures BasisPoints(amount, bps) <= amount
    ensures BasisPoints(amount, bps) * 10000 <= amount * bps
    ensures amount * bps < (BasisPoints(amount, bps) + 1) * 10000
    ensures bps == 0 ==> BasisPoints(amount, bps) == 0
    ensures bps == 10000 ==> BasisPoints(amount, bps) == amount
  {
    ProductBounds(amount, bps);
    amount * bps / 10000
  }

  // Discount and tax each use their own integer floor. The native adapter
  // only validates the JSON boundary and names these five tuple elements.
  function Observe(unitPrice: nat, quantity: nat, discountBps: nat, taxBps: nat): seq<int>
    requires discountBps <= 10000 && taxBps <= 10000
    ensures |Observe(unitPrice, quantity, discountBps, taxBps)| == 5
    ensures forall i :: 0 <= i < 5 ==> Observe(unitPrice, quantity, discountBps, taxBps)[i] >= 0
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[0] == unitPrice * quantity
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[1] <=
            Observe(unitPrice, quantity, discountBps, taxBps)[0]
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[0] ==
            Observe(unitPrice, quantity, discountBps, taxBps)[1] +
            Observe(unitPrice, quantity, discountBps, taxBps)[2]
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[3] <=
            Observe(unitPrice, quantity, discountBps, taxBps)[2]
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[4] ==
            Observe(unitPrice, quantity, discountBps, taxBps)[2] +
            Observe(unitPrice, quantity, discountBps, taxBps)[3]
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[1] ==
            unitPrice * quantity * discountBps / 10000
    ensures Observe(unitPrice, quantity, discountBps, taxBps)[3] ==
            Observe(unitPrice, quantity, discountBps, taxBps)[2] * taxBps / 10000
  {
    var subtotal := unitPrice * quantity;
    var discount := BasisPoints(subtotal, discountBps);
    var net := subtotal - discount;
    var tax := BasisPoints(net, taxBps);
    [subtotal, discount, net, tax, net + tax]
  }
}
