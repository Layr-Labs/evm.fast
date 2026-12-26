import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# Fast `mpt_init`, `evm_init`, and `header_hash` via `Tight.KeccakFast`

Replays `mpt_init`, `evm_init`, and `header_hash` over `Walk.HChunk.hd23I` with
`keccak256` overridden to `Tight.KeccakFast.bKeccakFast` (`50,844,883,090`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.KeccakInitFast
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String := ["mpt_init", "evm_init", "header_hash"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost Walk.HChunk.hd23I (nm "keccak256") Tight.KeccakFast.bKeccakFast)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (Walk.HChunk.hd23I_sound (σ := σ)) Tight.KeccakFast.keccak256_cost_fast)

def mptInitPrice : Nat := (state.1.lookup (nm "mpt_init")).getD 0
def evmInitPrice : Nat := (state.1.lookup (nm "evm_init")).getD 0
def headerHashPrice : Nat := (state.1.lookup (nm "header_hash")).getD 0

theorem mpt_init_cost {σ : Type} : CalleeCost σ guestCtx (nm "mpt_init") mptInitPrice :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by unfold mptInitPrice; decide_cbv)

theorem evm_init_cost {σ : Type} : CalleeCost σ guestCtx (nm "evm_init") evmInitPrice :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by unfold evmInitPrice; decide_cbv)

theorem header_hash_cost {σ : Type} : CalleeCost σ guestCtx (nm "header_hash") headerHashPrice :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by unfold headerHashPrice; decide_cbv)

#eval ("mptInitPrice", mptInitPrice)
#eval ("evmInitPrice", evmInitPrice)
#eval ("headerHashPrice", headerHashPrice)

end InitECandidate.Solver.Tight2.KeccakInitFast
