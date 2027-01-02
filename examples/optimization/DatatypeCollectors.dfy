module DatatypeCollectors {
  datatype Chain<T> = End(ghost proofWitness: int)
                    | Link(value: T, ghost evidence: int, next: Chain<T>)
                    | Alt(rest: Chain<T>, alternate: T, unused: int)
                    | Stop(ignored: Chain<T>, ghost evidence: int)

  function Build<T>(xs: seq<T>): Chain<T>
    decreases |xs|
  {
    if |xs| == 0 then End(0)
    else if |xs| % 2 == 0 then Alt(Build(xs[1..]), xs[0], 99)
    else Link(xs[0], 7, Build(xs[1..]))
  }

  function Collect<T, U>(a: int, ghost proofWitness: int, node: Chain<T>, b: int,
      head: (T, int, int) -> U, first: (int, Chain<T>) -> int,
      last: (int, Chain<T>) -> int): seq<U>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) =>
      [head(value, a, b)] + Collect(first(a + b, node), proofWitness + evidence, next,
        last(a - b, node), head, first, last)
    case Alt(rest, value, unused) =>
      [head(value, b, a)] + Collect(first(a - b, node), proofWitness + 1, rest,
        last(a + b, node), head, first, last)
    case Stop(ignored, evidence) => []
  }

  function Values<T>(node: Chain<T>): seq<T>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [value] + Values(next)
    case Alt(rest, value, unused) => [value] + Values(rest)
    case Stop(ignored, evidence) => []
  }

  function Nodes<T>(node: Chain<T>): seq<Chain<T>>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [node] + Nodes(next)
    case Alt(rest, value, unused) => [node] + Nodes(rest)
    case Stop(ignored, evidence) => []
  }

  function Carry(a: int, node: Chain<int>, prior: int -> int): seq<int -> int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) =>
      [(n: int) => a + value + prior(n)] + Carry(a + 1, next, (n: int) => a + value + n)
    case Alt(rest, value, unused) =>
      [(n: int) => a + value + prior(n)] + Carry(a + 1, rest, (n: int) => a + value + n)
    case Stop(ignored, evidence) => []
  }

  function CapturedNodes<T>(node: Chain<T>, inspect: Chain<T> -> int): seq<int -> int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [(n: int) => inspect(node) + n] + CapturedNodes(next, inspect)
    case Alt(rest, value, unused) => [(n: int) => inspect(node) + n] + CapturedNodes(rest, inspect)
    case Stop(ignored, evidence) => []
  }

  // Adjacent ordinary-recursion forms deliberately differ from singleton collectors.
  function Double(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [f(value), f(-value)] + Double(next, f)
    case Alt(rest, value, unused) => [f(value), f(-value)] + Double(rest, f)
    case Stop(ignored, evidence) => []
  }

  function Reverse(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => Reverse(next, f) + [f(value)]
    case Alt(rest, value, unused) => Reverse(rest, f) + [f(value)]
    case Stop(ignored, evidence) => []
  }

  function Same<T>(node: Chain<T>): (result: Chain<T>)
    ensures result == node
  { node }

  function Indirect(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [f(value)] + Indirect(Same(next), f)
    case Alt(rest, value, unused) => [f(value)] + Indirect(Same(rest), f)
    case Stop(ignored, evidence) => []
  }

  function Separate(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [f(value)] + Separate(next, f) + Separate(next, f)
    case Alt(rest, value, unused) => [f(value)] + Separate(rest, f) + Separate(rest, f)
    case Stop(ignored, evidence) => []
  }

  function SelfArgument(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) => [f(value + |SelfArgument(next, f)|)] + SelfArgument(next, f)
    case Alt(rest, value, unused) => [f(value + |SelfArgument(rest, f)|)] + SelfArgument(rest, f)
    case Stop(ignored, evidence) => []
  }
  function LetBefore(node: Chain<int>, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) =>
      var observed := f(value);
      [observed + f(-value)] + LetBefore(next, f)
    case Alt(rest, value, unused) =>
      var observed := f(value);
      [observed + f(-value)] + LetBefore(rest, f)
    case Stop(ignored, evidence) => []
  }

  function RecursiveState(node: Chain<int>, state: int, f: int -> int): seq<int>
    decreases node
  {
    match node
    case End(p) => []
    case Link(value, evidence, next) =>
      [f(value + state)] + RecursiveState(next, state + |RecursiveState(next, state, f)|, f)
    case Alt(rest, value, unused) =>
      [f(value + state)] + RecursiveState(rest, state + |RecursiveState(rest, state, f)|, f)
    case Stop(ignored, evidence) => []
  }

}

module DatatypeCollectorClients {
  import K = DatatypeCollectors

  function Numbers(xs: seq<int>, a: int, b: int): seq<int> {
    K.Collect(a, 19, K.Build(xs), b, (x: int, y: int, z: int) => x * 100 + y * 10 + z,
      (n: int, node: K.Chain<int>) => n, (n: int, node: K.Chain<int>) => n)
  }

  function Generic(xs: seq<seq<int>>): seq<seq<int>> {
    K.Collect(0, 19, K.Build(xs), 0, (x: seq<int>, a: int, b: int) => x + [a + b],
      (n: int, node: K.Chain<seq<int>>) => n + 1, (n: int, node: K.Chain<seq<int>>) => n - 1)
  }

  function Booleans(xs: seq<bool>): seq<bool> { K.Values(K.Build(xs)) }
  function Values(xs: seq<int>): seq<int> { K.Values(K.Build(xs)) }

  function ApplyAll(fs: seq<int -> int>, n: int): seq<int>
    decreases |fs|
  { if |fs| == 0 then [] else [fs[0](n)] + ApplyAll(fs[1..], n) }

  function Captures(xs: seq<int>, state: int, n: int): seq<int> {
    ApplyAll(K.Carry(state, K.Build(xs), (m: int) => m), n)
  }

  function Fallback(xs: seq<int>): seq<seq<int>> {
    var node := K.Build(xs);
    [K.Double(node, (x: int) => x * 2), K.Reverse(node, (x: int) => x * 2),
     K.Indirect(node, (x: int) => x * 2), K.Separate(node, (x: int) => x * 2),
     K.SelfArgument(node, (x: int) => x * 2)]
  }
}
