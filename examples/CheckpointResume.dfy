// CHECKPOINT-01/02: typed decision boundary only, not persistence or I/O.
// Identity tokens preserve equality; parsing and their native correspondence
// remain outside this proof. See coordinator/.../checkpoint_decision.ex.
module CheckpointResume {
  datatype Safety = SafeContinue | Idempotent | Ambiguous
  datatype Phase = Prepared | ProviderRecorded
  datatype Projection = Committed | Resumed | Missing | Mismatch
  datatype Identity = Identity(job: nat, employee: nat, step: nat)
  datatype Request = Request(identity: Identity, generation: nat, sequence: nat,
                             phase: Phase, safety: Safety, fingerprint: nat, cursor: nat)
  datatype Record = Record(owner: nat, identity: Identity, generation: nat, sequence: nat,
                           phase: Phase, safety: Safety, fingerprint: nat, cursor: nat)
  datatype Claim = Claim(owner: nat, identity: Identity, safety: Safety,
                         live: bool, postLockAdmitted: bool)
  datatype Optional<T> = Absent | Present(value: T)
  datatype Input = Input(request: Request, node: nat, claim: Optional<Claim>,
                         record: Optional<Record>, currentGeneration: nat)
  datatype State = State(journal: nat, cursor: nat, sequence: nat, generation: nat,
                         checkpoint: Projection, work: nat, capacity: nat, effects: nat)
  datatype Reason = ClaimMissing | StaleOwner | StaleGeneration | CheckpointMissing
                  | CheckpointMismatch | ClaimMismatch | StaleCursor | SafetyMismatch
                  | ClaimExpired | PostLockExpired | AlreadyResumed
  datatype Outcome = Accepted | Rejected(reason: Reason) | OutOfScope(safety: Safety)
  datatype Result = Result(state: State, outcome: Outcome, facts: seq<nat>)

  predicate ValidPhase(safety: Safety, phase: Phase) {
    if safety == SafeContinue then phase == ProviderRecorded else phase == Prepared
  }

  // Independently stated admission contract, including the positive case:
  // an implementation that simply rejects everything cannot satisfy this.
  predicate Ready(s: State, i: Input) {
    i.claim.Present? && i.record.Present? &&
    i.claim.value.owner == i.node && i.record.value.owner == i.node &&
    i.request.generation == i.currentGeneration == s.generation &&
    s.checkpoint == Committed &&
    i.record.value.cursor == s.cursor && i.record.value.sequence == s.sequence &&
    i.record.value.identity == i.request.identity &&
    i.record.value.generation == i.request.generation &&
    i.record.value.sequence == i.request.sequence &&
    i.record.value.phase == i.request.phase &&
    i.record.value.fingerprint == i.request.fingerprint &&
    i.claim.value.identity == i.request.identity &&
    i.request.phase == ProviderRecorded && i.request.safety == SafeContinue &&
    i.claim.value.safety == SafeContinue && i.record.value.safety == SafeContinue &&
    (i.request.cursor == 0 || i.request.cursor == i.record.value.cursor) &&
    i.claim.value.live && i.claim.value.postLockAdmitted
  }

  function Reject(s: State, reason: Reason): Result {
    Result(s, Rejected(reason), [])
  }

  // This is a separately maintained executable counterpart of the native
  // ordered guards. Its proof does not establish that Elixir implements it.
  function Decide(s: State, i: Input): Result
    ensures Decide(s, i).outcome.Accepted? <==> Ready(s, i)
    ensures !Decide(s, i).outcome.Accepted? ==>
              Decide(s, i).state == s && Decide(s, i).facts == []
    ensures Decide(s, i).outcome.Accepted? ==>
              Decide(s, i).state == s.(journal := s.journal + 1, checkpoint := Resumed) &&
              Decide(s, i).facts == [s.journal + 1]
    ensures Decide(s, i).state.work == s.work &&
            Decide(s, i).state.capacity == s.capacity && Decide(s, i).state.effects == s.effects
  {
    if i.claim.Absent? then Reject(s, ClaimMissing)
    else if i.claim.value.owner != i.node then Reject(s, StaleOwner)
    else if i.record.Present? && i.record.value.owner != i.node then Reject(s, StaleOwner)
    else if i.request.generation != i.currentGeneration || i.request.generation != s.generation
    then Reject(s, StaleGeneration)
    else if s.checkpoint == Missing || i.record.Absent? then Reject(s, CheckpointMissing)
    else if s.checkpoint == Mismatch then Reject(s, CheckpointMismatch)
    else if i.record.value.cursor != s.cursor || i.record.value.sequence != s.sequence
    then Reject(s, CheckpointMismatch)
    else if i.record.value.identity != i.request.identity ||
            i.record.value.generation != i.request.generation ||
            i.record.value.sequence != i.request.sequence ||
            i.record.value.phase != i.request.phase ||
            i.record.value.fingerprint != i.request.fingerprint then Reject(s, CheckpointMismatch)
    else if i.claim.value.identity != i.request.identity then Reject(s, ClaimMismatch)
    else if !ValidPhase(i.request.safety, i.request.phase) then Reject(s, CheckpointMismatch)
    else if i.request.cursor != 0 && i.request.cursor != i.record.value.cursor then Reject(s, StaleCursor)
    else if i.claim.value.safety != i.request.safety || i.record.value.safety != i.request.safety
    then Reject(s, SafetyMismatch)
    else if i.request.safety != SafeContinue then Result(s, OutOfScope(i.request.safety), [])
    else if !i.claim.value.live then Reject(s, ClaimExpired)
    else if !i.claim.value.postLockAdmitted then Reject(s, PostLockExpired)
    else if s.checkpoint == Resumed then Reject(s, AlreadyResumed)
    else Result(s.(journal := s.journal + 1, checkpoint := Resumed), Accepted, [s.journal + 1])
  }

  // A second call on the returned state never creates another resume fact.
  // This holds for every typed input, not just one recorded scenario.
  lemma ResumeAtMostOnce(s: State, i: Input)
    ensures !Decide(Decide(s, i).state, i).outcome.Accepted?
    ensures Decide(Decide(s, i).state, i).state == Decide(s, i).state
    ensures Decide(Decide(s, i).state, i).facts == []
  {
    if Decide(s, i).outcome.Accepted? {
      assert Decide(s, i).state.checkpoint == Resumed;
    }
  }

  lemma StaleGenerationCannotResume(s: State, i: Input)
    ensures i.request.generation != s.generation || i.request.generation != i.currentGeneration ==>
              !Decide(s, i).outcome.Accepted? && Decide(s, i).state == s && Decide(s, i).facts == []
  {}

  lemma WildcardDoesNotBypassDurableBinding(s: State, i: Input)
    ensures (i.record.Present? &&
             (i.record.value.cursor != s.cursor || i.record.value.sequence != s.sequence)) ==>
              !Decide(s, i).outcome.Accepted?
  {}

  lemma ChangedIdentityCannotResume(s: State, i: Input)
    ensures (i.record.Present? &&
             (i.record.value.identity != i.request.identity ||
              i.record.value.fingerprint != i.request.fingerprint)) ==>
              !Decide(s, i).outcome.Accepted?
  {}
}
