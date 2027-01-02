// Copyright (c) enosar. MIT License.
module CallHeavyTypes {
  datatype Lane = North | East | South | West
  datatype Context = Context(lane: Lane, bias: int, position: int)
  datatype Packet = Packet(amount: int, context: Context)

  function LaneAt(position: int): Lane {
    if position % 4 == 0 then North else if position % 4 == 1 then East
    else if position % 4 == 2 then South else West
  }

  function Rotate(lane: Lane): Lane {
    match lane
    case North => East
    case East => South
    case South => West
    case West => North
  }

  function LaneCode(lane: Lane): int {
    match lane
    case North => 0
    case East => 1
    case South => 2
    case West => 3
  }

  function Direction(lane: Lane): int {
    match lane
    case North => 1
    case East => -1
    case South => 1
    case West => -1
  }

  function BiasAt(seed: int, position: int): int { seed + position % 7 - 3 }
  function ContextAt(seed: int, position: int): Context {
    Context(LaneAt(position), BiasAt(seed, position), position)
  }
  function Advance(c: Context): Context { Context(Rotate(c.lane), c.bias + 2, c.position) }
  function Wrap(amount: int, c: Context): Packet { Packet(amount, c) }
  function Value(packet: Packet): int { packet.amount }
  function Frame(packet: Packet): Context { packet.context }
}
