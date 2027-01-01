module Additional {
  import A = AdvancedLibrary
  import H = Advanced
  function Linked(n: int): int { A.Offset(n) + H.Increment(n) }
}

function DefaultAdvanced(n: int): int { AdvancedLibrary.Nested.Scale(n) - 2 }
