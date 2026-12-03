import InitECandidate.Solver.KeyF.Sound
import InitECandidate.Solver.MemSafe.Entry

/-!
# Callee prices from `costF`

`calleeF_true`: an installed function's body priced without facts. `calleeF_arg`: priced with the one fact
`param_i ≤ b`, a conditional entry under `PreB i b`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact)

variable {σ : Type}

theorem calleeF_true {tU : MlS → Option Nat} {tC : MlS → Nat → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p)
    {p : ShardPair} (hv : PairValid p) {B : Nat} {L' : List BFact} (hc : costF tU tC [] p.2.2 = some (B, L')) :
    CalleeCost σ guestCtx p.1 B := by
  refine Inv.calleeCost_of_costP_true fun vs body callee rs hl => ?_
  obtain ⟨ret, hcode⟩ := hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hcode hl
  exact Inv.CostP.pre (costF_sound tU tC htU htC _ [] B L' hc).1 (fun _ _ _ f hf => by simp at hf)

theorem calleeF_arg {tU : MlS → Option Nat} {tC : MlS → Nat → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p)
    {p : ShardPair} (hv : PairValid p) {i : Nat} {x : MlS} (hx : (p.2.1[i]?).map Prod.fst = some x)
    {b B : Nat} {L' : List BFact} (hc : costF tU tC [(Fact.v x, b)] p.2.2 = some (B, L')) :
    Inv.CalleeCostP σ guestCtx p.1 (PreB i b) B := by
  intro vs body callee rs hl
  obtain ⟨ret, hcode⟩ := hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hcode hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  have hi : i < vs.length := by
    rcases Nat.lt_or_ge i vs.length with h | h
    · exact h
    · rw [List.getElem?_eq_none h] at hN; cases hN
  have hip : i < p.2.1.length := by rw [hlen]; exact hi
  obtain ⟨hb, -⟩ := hbind i hip hi
  rw [List.getElem?_eq_getElem hip] at hx
  simp only [Option.map_some, Option.some.injEq] at hx
  rw [hx] at hb
  rw [List.getElem?_eq_getElem hi] at hN
  refine (costF_sound tU tC htU htC _ [(Fact.v x, b)] B L' hc).1 s hs ?_ hg
  intro f hf
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
  subst hf
  intro v hv
  change s.locals.lookup x = _ at hv
  rw [hloc, hb, hN] at hv
  cases hv
  exact ⟨N, rfl, hle⟩

/-- `PreB` is monotone in the bound. -/
theorem preB_mono {f : MlS} {i b b' B : Nat} (h : Inv.CalleeCostP σ guestCtx f (PreB i b') B) (hb : b ≤ b') :
    Inv.CalleeCostP σ guestCtx f (PreB i b) B := by
  intro vs body callee rs hl s hs ⟨hloc, N, hN, hle⟩ hg
  exact h vs body callee rs hl s hs ⟨hloc, N, hN, by omega⟩ hg

end InitECandidate.Solver.KeyF
