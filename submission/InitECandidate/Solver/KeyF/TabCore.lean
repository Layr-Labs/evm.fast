import InitECandidate.Solver.KeyF.Callee
import InitECandidate.Solver.KeyL.Ins
import InitECandidate.Solver.Improvements.ThirdFqSmallCallee

/-!
# Tables for `costF`

A conditional table `c : List (f, i, b, p)` (callee `f` costs at most `p` when its argument `i` is a word `≤ b`),
looked up by `tCL` (the cheapest entry whose bound covers the caller's), sound when every entry is (`CondOk`).
`calleeT` / `calleeA`: the `costF` callee prices with the price stated through `Option.map Prod.fst` (no
metavariable for the out-facts in `decide_cbv` goals).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact)
open AcceptedCostOverrideRules

variable {σ : Type}

abbrev Cond := List (MlS × Nat × Nat × Nat)

def tCL (c : Cond) (f : MlS) (i b : Nat) : Option Nat :=
  ((c.filter fun e => e.1 == f && e.2.1 == i && decide (b ≤ e.2.2.1)).map (·.2.2.2)).min?

def CondOk (σ : Type) (c : Cond) : Prop :=
  ∀ e ∈ c, Inv.CalleeCostP σ guestCtx e.1 (PreB e.2.1 e.2.2.1) e.2.2.2

theorem tCL_sound {c : Cond} (hc : CondOk σ c) :
    ∀ f i b p, tCL c f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p := by
  intro f i b p h
  unfold tCL at h
  have hm := List.min?_mem h
  simp only [List.mem_map, List.mem_filter, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hm
  obtain ⟨e, ⟨he, ⟨rfl, rfl⟩, hb⟩, rfl⟩ := hm
  exact preB_mono (hc e he) hb

theorem condOk_cons {c : Cond} {f : MlS} {i b p : Nat}
    (h : Inv.CalleeCostP σ guestCtx f (PreB i b) p) (hc : CondOk σ c) : CondOk σ ((f, i, b, p) :: c) := by
  intro e he
  simp only [List.mem_cons] at he
  rcases he with rfl | he
  · exact h
  · exact hc e he

theorem calleeT {tU : MlS → Option Nat} {tC : MlS → Nat → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p)
    {p : ShardPair} (hv : PairValid p) {B : Nat} (hc : (costF tU tC [] p.2.2).map Prod.fst = some B) :
    CalleeCost σ guestCtx p.1 B := by
  obtain ⟨⟨B', L'⟩, h, rfl⟩ := Option.map_eq_some_iff.mp hc
  exact calleeF_true htU htC hv h

theorem calleeA {tU : MlS → Option Nat} {tC : MlS → Nat → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p)
    {p : ShardPair} (hv : PairValid p) {i : Nat} {x : MlS} (hx : (p.2.1[i]?).map Prod.fst = some x)
    {b B : Nat} (hc : (costF tU tC [(Fact.v x, b)] p.2.2).map Prod.fst = some B) :
    Inv.CalleeCostP σ guestCtx p.1 (PreB i b) B := by
  obtain ⟨⟨B', L'⟩, h, rfl⟩ := Option.map_eq_some_iff.mp hc
  exact calleeF_arg htU htC hv hx h

/-! ## The base tables -/

def s0 : TblState := overrideCost Walk.HChunk.hd22 (nm "fq_mul_small") 577

theorem s0_sound : StateSound σ guestCtx s0 :=
  overrideCost_sound Walk.HChunk.hd22_sound ThirdFqSmallCallee.small_cost

def c0 : Cond := [(nm "memeq", 2, 4096, 16388), (nm "common_prefix_length", 3, 4096, 4098),
  (nm "memzero", 1, 4096, 16388), (nm "memcpy", 2, 4096, 16388)]

theorem c0_ok : CondOk σ c0 := by
  intro e he
  simp only [c0, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl
  · exact KeyL.memeq_small
  · exact KeyL.cpl_small
  · exact Copy.memzero_small guestCtx_code
  · exact Copy.memcpy_small guestCtx_code

end InitECandidate.Solver.KeyF
