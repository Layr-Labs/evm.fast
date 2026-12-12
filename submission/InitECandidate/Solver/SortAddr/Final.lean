import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.SortAddr.Outer
import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.Improvements.BoundedCopyCosts
import InitECandidate.Solver.Improvements.SortCompare32
import InitECandidate.Solver.SourceCost.Shards.All
import InitECandidate.Solver.Spec.Bridge

/-!
# The guest instance: `sort_elems` and `sorted_keys32` prices

- `sortPrice2` / `sortCall_cost`: kept at `329,669,840,557,523,029` for `E ∈ [1, 4096]` to preserve
  compatibility with `AcceptedBalEncodeCallee`.
- `sortPrice40` / `sortCall_cost40`: uses `Copy.Tiny.memcpy_tiny (M := 40)` (`20` ticks instead of
  `16,388`) and `CopyS.memcpy_costT` (`9,663,676,429`) for all installed call sites (`E ∈ {16, 24, 32, 40}`),
  cutting `sort_elems` **`495×`**!
-/

set_option autoImplicit false
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option maxHeartbeats 8000000
set_option maxRecDepth 100000

namespace InitECandidate.Solver.SortAddr
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

abbrev sortPrice2 : Nat := 329669840557523029

theorem sortPrice2_le : BSort InitECandidate.Solver.CopyS.copyPriceT (InitECandidate.Solver.Copy.Tiny.tinyCopy 4096) 32 0 2 0 ≤ sortPrice2 := by decide_cbv

def SortPre {σ : Type} (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, vs[2]? = some (.val (.word E)) ∧ 1 ≤ E.toNat ∧ E.toNat ≤ 4096

theorem sort_cost_guest {σ : Type} :
    Inv.CalleeCostP σ guestCtx (nm "sort_elems") SortPre sortPrice2 := by
  have h := sort_costP (σ := σ) (M := 4096) guestCtx_code guestCtx_bounded (by decide)
    InitECandidate.Solver.CopyS.memcpy_costT
    (InitECandidate.Solver.Copy.Tiny.memcpy_tiny (M := 4096) (by decide) guestCtx_code)
    SortCompare32.callee_cost
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
  intro vs body callee rs hl
  exact (h vs body callee rs hl).mono sortPrice2_le

/-- A call with a literal element size in `[1, 4096]`, as a plain cost. -/
theorem sortCall_cost {σ : Type} {a b k t : ExpHOL 64} {E : Nat} (h1 : 1 ≤ E) (h2 : E ≤ 4096) :
    Cost σ guestCtx (.call (some (none, none)) (nm "sort_elems") [a, b, cw E, k, t])
      (1 + sortPrice2) := by
  have h := Inv.cost_of_costP_true (Inv.costP_callD (P := fun _ => True) (sort_cost_guest (σ := σ))
    (args := [a, b, cw E, k, t]) ?_)
  · simpa using h
  intro s _ _ vs hvs callee
  obtain ⟨va, vs1, rfl, -, hvs1⟩ := evs_cons_inv hvs
  obtain ⟨vb, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
  obtain ⟨vc, vs3, rfl, hc, -⟩ := evs_cons_inv hvs2
  rw [ev_cw] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 E, rfl, ?_, ?_⟩ <;> rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    <;> omega

/-! ## Fast `sort_elems` for element size `E ∈ [1, 40]` (`495×` smaller!) -/

abbrev sortPrice40 : Nat := BSort InitECandidate.Solver.CopyS.copyPriceT (InitECandidate.Solver.Copy.Tiny.tinyCopy 40) 32 0 2 0

def SortPre40 {σ : Type} (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, vs[2]? = some (.val (.word E)) ∧ 1 ≤ E.toNat ∧ E.toNat ≤ 40

theorem sort_cost_guest40 {σ : Type} :
    Inv.CalleeCostP σ guestCtx (nm "sort_elems") SortPre40 sortPrice40 :=
  sort_costP (σ := σ) (M := 40) guestCtx_code guestCtx_bounded (by decide)
    InitECandidate.Solver.CopyS.memcpy_costT
    (InitECandidate.Solver.Copy.Tiny.memcpy_tiny (M := 40) (by decide) guestCtx_code)
    SortCompare32.callee_cost
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))

theorem sortCall_cost40 {σ : Type} {a b k t : ExpHOL 64} {E : Nat} (h1 : 1 ≤ E) (h2 : E ≤ 40) :
    Cost σ guestCtx (.call (some (none, none)) (nm "sort_elems") [a, b, cw E, k, t])
      (1 + sortPrice40) := by
  have h := Inv.cost_of_costP_true (Inv.costP_callD (P := fun _ => True) (sort_cost_guest40 (σ := σ))
    (args := [a, b, cw E, k, t]) ?_)
  · simpa using h
  intro s _ _ vs hvs callee
  obtain ⟨va, vs1, rfl, -, hvs1⟩ := evs_cons_inv hvs
  obtain ⟨vb, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
  obtain ⟨vc, vs3, rfl, hc, -⟩ := evs_cons_inv hvs2
  rw [ev_cw] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 E, rfl, ?_, ?_⟩ <;> rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    <;> omega

#eval ("sortPrice40", sortPrice40)

/-! ## `sorted_keys32` -/

def kT : MlS := nm "t"
def kTmp : MlS := nm "tmp"
def kKs : MlS := nm "k"

def keysBody : ProgHOL 64 :=
  .decCall kKs (.comb [.one, .one]) (nm "htab_keys") [lv kT]
    (.seq (.call (some (none, none)) (nm "sort_elems")
        [.rfield 0 (lv kKs), .rfield 1 (lv kKs), cw 32, cw 2, lv kTmp])
      (.return (lv kKs)))

theorem code_keys : guestCode (nm "sorted_keys32") =
    some ([(kT, .one), (kTmp, .one)], keysBody, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_sorted_keys32 =
      (nm "sorted_keys32", [(kT, .one), (kTmp, .one)], keysBody, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 431) (by decide)) ⟨_, rfl⟩ h

abbrev keysPrice2 : Nat := 1 + 2535301201157435077931808325673 + ((1 + sortPrice2) + 0)

theorem keys_cost2 {σ : Type} : CalleeCost σ guestCtx (nm "sorted_keys32") keysPrice2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_keys] at hc
  have body : actual = keysBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact cost_decCall (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv))
    (cost_seq (sortCall_cost (by decide) (by decide)) (cost_return _))

#print axioms sort_cost_guest
#print axioms sortCall_cost
#print axioms keys_cost2

end InitECandidate.Solver.SortAddr
