import InitECandidate.Solver.RlpLen.Cost
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.SourceCost.Shards.All
import InitECandidate.Solver.Improvements.BoundedCopyCosts
import InitECandidate.Solver.Improvements.BoundedZero
import InitECandidate.Solver.Improvements.BoundedEqual
import InitECandidate.Solver.Improvements.TrieReference
import InitECandidate.Solver.Spec.P256Fold
import InitECandidate.Solver.SourceCost.LoopExtra.Arith.GuestPure

/-!
# The accepted table with six tighter primitive prices

`htab_first_diff`, `rlp_read_length` (new, `HtFd`, `RlpLen`) and `memcpy`, `memzero`, `memeq`,
`keccak256` (proved in the accepted tree, `BoundedCopyCosts`, `BoundedZero`, `BoundedEqual`,
`TrieReference`) put in front of `Shards.finalState`, without any replay. `costFinP` is the table
analyzer over it; it evaluates cheaply.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS ProgHOL ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def primBase : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost Shards.finalState
    (nm "htab_first_diff") HtFd.fdPrice) (nm "rlp_read_length") RlpLen.rlPrice)
    (nm "memcpy") BoundedCopyCosts.copyPrice) (nm "memzero") BoundedZero.zeroPrice)
    (nm "memeq") BoundedEqual.price) (nm "keccak256") TrieReference.hashPrice

theorem primBase_sound {σ : Type} : StateSound σ guestCtx primBase :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound Shards.finalState_sound_guest HtFd.fd_cost)
      RlpLen.rl_cost) BoundedCopyCosts.memcpy_cost) BoundedZero.memzero_cost)
    BoundedEqual.callee_cost) TrieReference.hashCost

def costFinP (p : ProgHOL 64) : Option Nat :=
  costA (fun g => primBase.1.lookup g) (fun g => primBase.2.1.contains g)
    (fun g => (primBase.2.1.contains g || primBase.2.2.contains g)) p

theorem cost_guest_costAP {σ : Type} {p : ProgHOL 64} {B : Nat} (h : costFinP p = some B) :
    Cost σ guestCtx p B := by
  obtain ⟨ht, hef, hefz⟩ := primBase_sound (σ := σ)
  have hefz' : ∀ g, (primBase.2.1.contains g || primBase.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound ht hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

end InitECandidate.Solver.Tight
