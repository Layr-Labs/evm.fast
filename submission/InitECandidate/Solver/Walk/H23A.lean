import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Walk.HFind

/-!
# The analyzer over the strided-copy table `hd23I`

`costFinH23`: `costFinH` with the callee bounds of `HChunk.hd23I` (`hFind23`) in place of `hd22`'s.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def tblH23 (g : MlS) : Option Nat :=
  match hFind23 g with
  | some B => some B
  | none => Shards.finalState.1.lookup g

theorem tblH23_sound {σ : Type} : TblSound σ guestCtx tblH23 := by
  intro g B hg
  unfold tblH23 at hg
  cases hf : hFind23 g with
  | some B' =>
    rw [hf] at hg
    cases hg
    exact hFind23_cost hf
  | none =>
    rw [hf] at hg
    exact (Shards.finalState_sound_guest (σ := σ)).1 g B hg

def costFinH23 (p : Flapjack.Pancake.PanLang.ProgHOL 64) : Option Nat :=
  costA tblH23 (fun g => Shards.finalState.2.1.contains g)
    (fun g => (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g)) p

theorem cost_guest_costAH23 {σ : Type} {p : Flapjack.Pancake.PanLang.ProgHOL 64} {B : Nat}
    (h : costFinH23 p = some B) : Cost σ guestCtx p B := by
  obtain ⟨-, hef, hefz⟩ := Shards.finalState_sound_guest (σ := σ)
  have hefz' : ∀ g, (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound tblH23_sound hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

end InitECandidate.Solver.Walk
