import InitECandidate.Solver.Addr35.AnalyzerX
import InitECandidate.Solver.Addr35.Step
import InitECandidate.Solver.Tight.Step

/-!
# The table replay step with `costAX`

`stepX st p` re-prices `p`'s body with `costAX` over `st` and keeps the smaller of the old and new bound; the
escape sets are unchanged.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.AddrX
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS ProgHOL ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def newBX (st : TblState) (p : ShardPair) : Option Nat :=
  costAX (fun g => st.1.lookup g) (fun g => st.2.1.contains g)
    (fun g => st.2.1.contains g || st.2.2.contains g) p.2.2

def betterX (old : Option Nat) (B : Nat) : Bool :=
  match old with
  | some o => decide (B < o)
  | none => true

def stepX (st : TblState) (p : ShardPair) : TblState :=
  match newBX st p with
  | some B =>
    match betterX (st.1.lookup p.1) B with
    | true => ((p.1, B) :: st.1, st.2)
    | false => st
  | none => st

theorem stepX_sound {σ : Type} {st : TblState} {p : ShardPair} (hp : PairValid p)
    (hs : StateSound σ guestCtx st) : StateSound σ guestCtx (stepX st p) := by
  obtain ⟨rs, hf⟩ := hp
  obtain ⟨ht, hef, hefz⟩ := hs
  have hefz' : ∀ g, (st.2.1.contains g || st.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  have body_of : ∀ vs bd cl r,
      PanSemStateFiniteExact.lookupCodeHOLFinite guestCtx.code.lookup p.1 vs = some (bd, cl, r) → bd = p.2.2 := by
    intro vs bd cl r hl
    obtain ⟨ps', hcode⟩ := lookupCode_some hl
    rw [guestCtx_code, hf] at hcode
    simp only [Option.some.injEq, Prod.mk.injEq] at hcode
    exact hcode.2.1.symm
  unfold stepX
  split
  · rename_i B hB
    split
    · refine ⟨?_, hef, hefz⟩
      intro g Bg hg vs bd cl r hl
      by_cases hgf : g = p.1
      · subst hgf
        simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hg
        subst hg
        rw [body_of vs bd cl r hl]
        exact costAX_sound ht hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
          (InitECandidate.Solver.Spec.p256Rule guestCtx_code) _ _ hB
      · have : (g == p.1) = false := by simpa using hgf
        simp only [List.lookup, this] at hg
        exact ht g Bg hg vs bd cl r hl
    · exact ⟨ht, hef, hefz⟩
  · exact ⟨ht, hef, hefz⟩

theorem replayX_sound {σ : Type} (names : List String) {st : TblState}
    (hs : StateSound σ guestCtx st) :
    StateSound σ guestCtx ((ThirdNamedCostReplay.entries names).foldl stepX st) :=
  AcceptedCostOverrideCore.foldl_invariant stepX (ThirdNamedCostReplay.entries names)
    (fun p hp _ hst => stepX_sound (ThirdNamedCostReplay.entries_installed names p hp) hst) st hs

end InitECandidate.Solver.AddrX
