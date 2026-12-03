import InitECandidate.Solver.Dst.Ds

/-!
# `htab_union_into` with a small source table

```
fun 1 htab_union_into(1 dst, 1 src) {
  var cap = lds 1 (src + 24);  var i = 0;
  while i < cap { var {1,1,1} s = htab_item(src, i); if s.0 != 0 { htab_set(dst, s.1, s.2); } i = i + 1; }
  return 0; }
```
The loop runs `cap = M(src + 24)` times (the local is kept), so a source count `≤ 4127616` (a live table under
`G`, `CsrCost.Span.g_table_count_live_span`) bounds it: `un_cost`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

def unLoopBody : ProgHOL 64 :=
  .decCall (nm "s") (.comb [.one, .one, .one]) (nm "htab_item") [lv (nm "src"), lv (nm "i")]
    (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "s"))) (cw 0))
        (.call (some (none, none)) (nm "htab_set")
          [lv (nm "dst"), .rfield 1 (lv (nm "s")), .rfield 2 (lv (nm "s"))])
        .skip)
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

def unWhile : ProgHOL 64 := .while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) unLoopBody

def unBody : ProgHOL 64 :=
  .dec (nm "cap") .one (.load .one (.op .add [lv (nm "src"), cw 24]))
    (.dec (nm "i") .one (cw 0) (.seq unWhile (.return (cw 0))))

def unParams : List (MlS × ShapeHOL) := [(nm "dst", .one), (nm "src", .one)]

theorem code_un : guestCode (nm "htab_union_into") = some (unParams, unBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_htab_union_into = (nm "htab_union_into", unParams, unBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 400) (by decide)) ⟨_, rfl⟩ h


def bUBody : Nat := 180388626656

theorem un_body_cost {σ : Type} : Cost σ guestCtx unLoopBody bUBody :=
  CompactCostReplay.program_cost costs_sound (by decide_cbv)

variable {σ : Type}

theorem un_keeps_cap : Keeps σ (nm "cap") unLoopBody := keepsB_sound _ _ (by decide)
theorem un_steps_i : Steps σ (nm "i") (stepFun true) unLoopBody := stepsB_sound _ true _ (by decide)

theorem un_body_step {C : Nat} (hC : C < 2 ^ 63) (s : PanSemStateFiniteExact 64 σ)
    (hI : LI C s) (hc : CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "cap"))))
    (hr : (evaluateHOLFiniteState s unLoopBody).1 = none ∨
      (evaluateHOLFiniteState s unLoopBody).1 = some .continue) :
    LI C (evaluateHOLFiniteState s unLoopBody).2 ∧
      mu (evaluateHOLFiniteState s unLoopBody).2 < mu s := by
  obtain ⟨w, x, hw, hx, hwC, hxw⟩ := hI
  have hlt := guard_lt hx hw (by omega) hxw hc
  have hk := un_keeps_cap (σ := σ) s (by rcases hr with h | h <;> simp [LoopExit, h])
  have hs := un_steps_i (σ := σ) s x hx hr
  rw [hw] at hk
  have hsucc : (x + 1).toNat = x.toNat + 1 := by
    rw [BitVec.toNat_add]
    have : (1 : BitVec 64).toNat = 1 := rfl
    rw [this, Nat.mod_eq_of_lt (by omega)]
  change _ = some (ValueHOL.val (HolWordLab.word (x + 1))) at hs
  refine ⟨⟨w, x + 1, hk, hs, hwC, by omega⟩, ?_⟩
  rw [mu_eq hk hs, mu_eq hw hx]; omega

theorem un_while_costP {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CostP σ guestCtx (LI C) unWhile (C * (bUBody + 1)) := by
  unfold unWhile
  refine AcceptedExactWhileCost.costP_while_exact (I := LI C) mu C (fun s h => h) (fun _ => rfl)
    (Inv.costP_of_cost un_body_cost) ?_ ?_ ?_ ?_
  · intro s _ ⟨hI, hc⟩ _ hr
    exact (un_body_step hC s hI hc hr).1
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨hI, hc, hk⟩ _ hr
    have := (un_body_step hC s hI hc hr).2
    omega

def bUn : Nat := CC * (bUBody + 1) + 0

/-- The precondition: the source table's count word is at most `CC`. -/
def UnPre (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ d c : BitVec 64, vs = [.val (.word d), .val (.word c)] ∧ Inv.CNT s.memory c ≤ CC

theorem un_cost : Inv.CalleeCostP σ guestCtx (nm "htab_union_into") UnPre bUn := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hb⟩ := lookupCode_gen code_un hl
  unfold unBody bUn
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, d, c, rfl, hc⟩ v hv -
  have hsrc : s.locals.lookup (nm "src") = some (.val (.word c)) := by
    rw [hloc]; exact (hb 1 (by simp [unParams]) (by simp)).1
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev s (lv (nm "src")) = some (.val (.word c)) := by rw [ev_lv]; exact hsrc
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True) ((un_while_costP (C := CC) (by unfold CC; norm_num)).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return (cw 0)))
  rintro t - rfl
  refine ⟨rd s.memory (c + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (c + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (c + BitVec.ofNat 64 24); rfl
  · exact hc

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.un_cost
