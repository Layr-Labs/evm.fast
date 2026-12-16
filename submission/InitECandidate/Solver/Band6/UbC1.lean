import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Improvements.BuilderHeapCount
import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Improvements.BuilderCapDeclarations
import InitECandidate.Solver.Band6.Loop
import InitECandidate.Solver.MemSafe.Frames.FinCost
import InitECandidate.Solver.BalR.RemoveK
import InitECandidate.Solver.BalR.RemoveFast
import InitECandidate.Solver.Band6.BalAddFast
import InitECandidate.Solver.MemSafe.Bal.RemoveChange
import InitECandidate.Solver.MemSafe.Bn.Code
import InitECandidate.Solver.Band3.GetAcctFast2
import InitECandidate.Solver.Walk.HFind23

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.warning false

/-!
# The cost walk of `update_builder_from_tx`: combinators and the account loop (Band6)

The walk mirrors the memory-safety walk (`MemSafe/Bal/Ub*.lean`): every node is a `CostP` under the same
tracked state `PE cs Γ0 s0 p0 E F`, so that the loop invariants and the memory facts of the memory-safety
lemmas (`HoareG`) are reused through `hoare_of_hoareG`.
-/

namespace InitECandidate.Solver.Band6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Bal InitECandidate.Solver.Band3
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Stor

variable {σ : Type}

section c1
variable {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

theorem pe_clk (hH : HooksLawful guestC (guestHooksR (σ := σ))) {E : Env} {F : Gam → Prop} {s : State σ}
    (h : PE cs Γ0 s0 p0 E F s) : PE cs Γ0 s0 p0 E F (decClockHOLFinite s) := by
  obtain ⟨Γ, hIV, hLL, hFF⟩ := h
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, hLL, hFF⟩

/-- A `HoareG` body keeps the tracked state on normal completion. -/
theorem inv_of_hoareG {body : ProgHOL 64} {P : State σ → Prop} {L : Gam → State σ → Prop}
    (h : HoareG σ guestCtx P body (RR cs Γ0 s0 p0 L)) :
    Hoare σ guestCtx P body (fun r t => r = none → ∃ Γ, PI cs Γ0 s0 p0 L Γ t) := by
  intro s hs hp ht hr
  have := hoare_of_hoareG h s hs hp ht
  rw [hr] at this
  rcases this with ⟨-, Γ, hpi⟩ | ⟨hne, -⟩
  · exact ⟨Γ, hpi⟩
  · exact absurd rfl hne


/-- `var n = e; body`. -/
theorem cdecE (hH : HooksLawful guestC (guestHooksR (σ := σ))) {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Prop) {B : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) F) body B) :
    Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) B := by
  refine Inv.costP_dec fun s hs hp v hv hsh => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine Inv.CostP.pre (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)) (fun t _ ht => ?_)
  subst ht
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF⟩

/-- `var n = e; body` with the value fact `G` that mentions the typing. -/
theorem cdecEF (hH : HooksLawful guestC (guestHooksR (σ := σ))) {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Gam → Prop) {B : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v Γ)
    (hbody : ∀ v, Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) (fun Γ => F Γ ∧ G v Γ)) body B) :
    Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) B := by
  refine Inv.costP_dec fun s hs hp v hv hsh => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine Inv.CostP.pre (hbody v) (fun t _ ht => ?_)
  subst ht
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v,
    hFF, hfact Γ s v ⟨hIV, hLL, hFF⟩ hv⟩

/-- `var n = e; body` with an untracked value. -/
theorem cdecU (hH : HooksLawful guestC (guestHooksR (σ := σ))) {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {E : Env} {F : Gam → Prop} {B : Nat} (hn : E n = none)
    (hbody : Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) body B) :
    Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) B := by
  refine Inv.costP_dec fun s hs hp v hv hsh => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine Inv.CostP.pre hbody (fun t _ ht => ?_)
  subst ht
  refine ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, fun y w hy => ?_, hFF⟩
  have hne : n ≠ y := fun e => by rw [← e, hn] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL y w hy)

end c1

/-! ## Loop 1 -/

/-- `bal_remove_change(addr, which, esz, idx)` with `16 ≤ esz ≤ 4096`: `htab_get`, then the
stride-aware `bal_list_remove_idx` (`BalR.blr_calleeK 16`). -/
abbrev brcP : Nat := 1 + 44023414832 + (max 0 0 + ((1 + BalR.blrPKFast 16 + 0) + 0))

def BrcPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, vs[2]? = some (.val (.word E)) ∧ 16 ≤ E.toNat ∧ E.toNat ≤ 4096

theorem brc_callee : Inv.CalleeCostP σ guestCtx (nm "bal_remove_change") BrcPre brcP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, -, hC, -⟩ :=
    InitECandidate.Solver.MemSafe.Bn.lookupCode_four code_bal_remove_change (by decide) hl
  refine Inv.CostP.mono (P := fun t => ∃ E : BitVec 64, t.locals.lookup (nm "esz") = some (.val (.word E)) ∧
    16 ≤ E.toNat ∧ E.toNat ≤ 4096) ?_ le_rfl |>.pre ?_
  · unfold rcBody
    have hg : CalleeCost σ guestCtx (nm "htab_get") 44023414832 :=
      InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
    refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hg)
      (fun _ _ _ _ _ _ => trivial) (funSpec_true _)
      fun s _ hE _ _ _ v st _ _ _ => Inv.CostP.pre (P := fun t => ∃ E : BitVec 64,
        t.locals.lookup (nm "esz") = some (.val (.word E)) ∧ 16 ≤ E.toNat ∧ E.toNat ≤ 4096) ?_ ?_
    · refine Inv.costP_seq (R := fun t => ∃ E : BitVec 64, t.locals.lookup (nm "esz") = some (.val (.word E)) ∧
        16 ≤ E.toNat ∧ E.toNat ≤ 4096) (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
      · intro t _ ⟨E, hE, h1, h2⟩ _ hn
        exact ⟨E, (keepsB_sound (σ := σ) (nm "esz") _ (by decide_cbv) t (Or.inl hn)).trans hE, h1, h2⟩
      · refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD (BalR.blr_calleeK_fast 16 (by decide)) ?_)
          (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        rintro t _ ⟨E, hE, h1, h2⟩ vs he _
        obtain ⟨va, vb, vc, rfl, _, hb, _⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' he
        have : ev t (lv (nm "esz")) = some (.val (.word E)) := hE
        rw [this] at hb
        cases hb
        exact ⟨E, rfl, h1, h2⟩
    · rintro t _ rfl
      obtain ⟨E, hE, h1, h2⟩ := hE
      exact ⟨E, by rw [TxAl.lk_setVar_ne (by decide)]; exact hE, h1, h2⟩
  · rintro s _ ⟨hloc, E, hE, h1, h2⟩
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hE
    subst hE
    exact ⟨E, by rw [hloc]; exact hC, h1, h2⟩

theorem brc_call (a b c : ExpHOL 64) (W : Nat) (hW1 : 16 ≤ W) (hW2 : W ≤ 4096) :
    Cost σ guestCtx (callD (nm "bal_remove_change") [a, b, cw W, c]) (1 + brcP + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD brc_callee ?_
  intro s _ _ vs he _
  obtain ⟨va, r1, rfl, -, h1⟩ := evs_cons_inv he
  obtain ⟨vb, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨vc, r3, rfl, hc, -⟩ := evs_cons_inv h2
  rw [ev_cw] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 W, rfl, ?_, ?_⟩ <;>
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] <;> omega

section l1
open InitECandidate.Solver.Walk (hFind23_cost)

set_option cbv.maxSteps 4000000000 in
theorem cost_ubEq : Cost σ guestCtx ubEq
    (max (1 + bAbcFast + 0) (1 + brcP + 0) +
      (max (1 + bAncFast + 0) (1 + brcP + 0) +
        ((1 + 9663676429 + 0) + max (1 + 351113576877 + (1 + bAccFast + 0)) (1 + brcP + 0)))) := by
  unfold ubEq ubCode
  exact cost_seq (cost_ite (cost_call abc_cost_fast (by intro _ _ _ _ h; cases h))
      (brc_call _ _ _ 40 (by decide) (by decide)))
    (cost_seq (cost_ite (cost_call anc_cost_fast (by intro _ _ _ _ h; cases h))
        (brc_call _ _ _ 16 (by decide) (by decide)))
      (cost_seq (cost_call (hFind23_cost (by decide_cbv)) (by intro _ _ _ _ h; cases h))
        (cost_ite (cost_decCall (hFind23_cost (by decide_cbv))
            (cost_call acc_cost_fast (by intro _ _ _ _ h; cases h)))
          (brc_call _ _ _ 24 (by decide) (by decide)))))

abbrev bEq : Nat :=
  max (1 + bAbcFast + 0) (1 + brcP + 0) +
      (max (1 + bAncFast + 0) (1 + brcP + 0) +
        ((1 + 9663676429 + 0) + max (1 + 351113576877 + (1 + bAccFast + 0)) (1 + brcP + 0)))

/-- The account-loop body: `htab_item`, then the found-account update. -/
abbrev bL1 : Nat :=
  1 + 0 + (max (1 + Band3.GetAcctFast2.pIdxStartAcct + (max (0 + (0 + 0)) 0 + (1 + 0 + bEq))) 0 + 0)

set_option cbv.maxSteps 4000000000 in
theorem cost_l1 : Cost σ guestCtx ubL1Body bL1 := by
  have hpost : Cost σ guestCtx ubPost (max (0 + (0 + 0)) 0 + (1 + 0 + bEq)) := by
    unfold ubPost ubAssigns
    exact cost_seq (cost_ite (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) cost_skip)
      (cost_decCall (hFind23_cost (f := nm "u256_eq") (B := 0) (by decide_cbv)) cost_ubEq)
  have hthen : Cost σ guestCtx ubThen
      (1 + Band3.GetAcctFast2.pIdxStartAcct + (max (0 + (0 + 0)) 0 + (1 + 0 + bEq))) := by
    unfold ubThen
    exact cost_dec (cost_dec (cost_decCall Band3.GetAcctFast2.idx_start_account_cost
      (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec hpost))))))))
  unfold ubL1Body
  exact cost_decCall (hFind23_cost (f := nm "htab_item") (B := 0) (by decide_cbv))
    (cost_seq (cost_ite hthen cost_skip) (cost_assign _ _ _))

end l1

section c2
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

/-- The account loop. -/
theorem c_loop1 (Ent : UbEnt Γ0 s0 p0) (IDX AW CW : BitVec 64) (hCW : CW.toNat ≤ BuilderHeapCountFast.cap20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX AW CW (BitVec.ofNat 64 0)) (FL AW)) ubLoop1
      ((BuilderHeapCountFast.cap20) * (bL1 + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop1
  refine Inv.CostP.pre (BoundedInitializedLoop.costP_while_local_cap (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL IDX AW CW IW) (FL AW) s)
    (i := nm "i") (cap := nm "cap") (body := ubL1Body)
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩) (Inv.costP_of_cost cost_l1) ?_
    (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "cap") _ (by decide_cbv))) ?_
  · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
    exact ⟨_, inv_of_hoareG (ub_l1_body Ent IDX AW CW IW) s hs hpe ht hr⟩
  · intro s _ h
    refine ⟨⟨_, h⟩, ⟨0, ?_, by decide⟩, ⟨CW, ?_, hCW⟩⟩
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "i") _ (by simp (config := {decide := true}) [EL, Env.set])
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "cap") _ (by simp (config := {decide := true}) [EL, Env.set])

end c2

end InitECandidate.Solver.Band6

#print axioms InitECandidate.Solver.Band6.c_loop1
