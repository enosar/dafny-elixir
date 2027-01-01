module SequenceLibrary {
  function Offset(x: int): int
    ensures Offset(x) == x + 17
  { x + 17 }
}
