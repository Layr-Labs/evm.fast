import InitECandidate.Solver.Tight.Prim
import InitECandidate.Solver.SourceCost.ManualSound

/-! The minimum-keeping table step and the "delta in front of the primitive table" states used
by the chunked replay (`Tight/Chunk/*`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Tight
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS ProgHOL ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def keep (st fresh : TblState) (f : MlS) : Bool :=
  match st.1.lookup f, fresh.1.lookup f with
  | some old, some new => decide (old ≤ new)
  | _, _ => false

/-- Keep the old state when the fresh step is not better. -/
def pick (st fresh : TblState) (f : MlS) : TblState :=
  if keep st fresh f then st else fresh

def mstep (st : TblState) (p : ShardPair) : TblState :=
  pick st (tblStep2 st p) p.1

theorem mstep_sound {σ : Type} {st : TblState} {p : ShardPair} (hp : PairValid p)
    (hs : StateSound σ guestCtx st) : StateSound σ guestCtx (mstep st p) := by
  unfold mstep pick
  split
  · exact hs
  · exact tblStep2_sound manualEntries_sound guestCtx_code guestCtx_bounded st p hp hs

theorem replay_sound {σ : Type} (names : List String) {st : TblState}
    (hs : StateSound σ guestCtx st) :
    StateSound σ guestCtx ((ThirdNamedCostReplay.entries names).foldl mstep st) :=
  AcceptedCostOverrideCore.foldl_invariant mstep (ThirdNamedCostReplay.entries names)
    (fun p hp _ hst => mstep_sound (ThirdNamedCostReplay.entries_installed names p hp) hst) st hs

/-- A state given by new entries in front of the primitive table. -/
def mk (d1 : List (MlS × Nat)) (d2 d3 : List MlS) : TblState :=
  (d1 ++ primBase.1, d2 ++ primBase.2.1, d3 ++ primBase.2.2)

theorem mk_nil : mk [] [] [] = primBase := rfl

end InitECandidate.Solver.Tight
