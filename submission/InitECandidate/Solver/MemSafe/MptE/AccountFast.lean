import InitECandidate.Solver.MemSafe.MptE.AccountCode
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Spec.Inv.HtabFind
import InitECandidate.Solver.Walk.HFind23

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.MptE

open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

private def EaZ (s : State σ) : Prop :=
  ∃ z : BitVec 64, s.locals.lookup (nm "z") = some (.val (.word z)) ∧ z.toNat ≤ 32

private abbrev eaStepFast : ProgHOL 64 :=
  (.seq (.ite (.cmp .notEqual (.loadByte (.op .add [gScr, (lv (nm "z"))])) (cw 0))
      .break .skip)
    (.assign .local (nm "z") (.op .add [(lv (nm "z")), (cw 1)])))

private theorem eaStep_hoare :
    Hoare σ guestCtx (fun s => EaZ s ∧ CondTrue s (.cmp .lower (lv (nm "z")) (cw 32))) eaStepFast
      (fun r t => (r = none → EaZ t) ∧ (r = some .continue → EaZ t) ∧
        (r = some .break → (none : Option (PanSemResultExact 64)) = none → EaZ t) ∧
        (∀ v, r = some (.returned v) → r = none → EaZ t)) := by
  refine Spec.hoare_seq (R := fun r t =>
      (r = none ∧ ∃ z : BitVec 64, t.locals.lookup (nm "z") = some (.val (.word z)) ∧ z.toNat < 32) ∨
      (r = some .break ∧ EaZ t)) ?_ ?_ ?_
  · refine Spec.hoare_ite ?_ ?_
    · exact Inv.hoare_break (fun s _ h => Or.inr ⟨rfl, h.1.1⟩)
    · refine Spec.hoare_skip fun s _ h => Or.inl ⟨rfl, ?_⟩
      obtain ⟨z, hz, -⟩ := h.1.1
      obtain ⟨v, hv, hlt⟩ := cond_var_const h.1.2
      rw [hz] at hv
      cases hv
      exact ⟨z, hz, by simpa using Divm.lower_true hlt⟩
  · intro r t _ hr _ h
    rcases h with ⟨hn, -⟩ | ⟨hb, hz⟩
    · exact absurd hn hr
    · subst r
      exact ⟨(fun h => nomatch h), (fun h => nomatch h), (fun _ _ => hz), (fun _ h => nomatch h)⟩
  · refine Spec.hoare_assign ?_
    intro s _ h v hv _
    rcases h with ⟨-, z, hz, hzlt⟩ | ⟨hb, -⟩
    · rw [ev_add2 (ev_lw hz) (ev_cw _ 1)] at hv
      cases hv
      refine ⟨(fun _ => ⟨z + 1, lk_set_self _ _ _, ?_⟩), (fun h => nomatch h),
        (fun h => nomatch h), (fun _ h => nomatch h)⟩
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
      omega
    · cases hb

private theorem eaLoop_hoare : Hoare σ guestCtx EaZ eaLoop (fun r t => r = none → EaZ t) := by
  unfold eaLoop
  refine Spec.hoare_while (I := EaZ) (fun _ h => h) eaStep_hoare ?_
  intro s _ h _
  exact fun _ => h

private theorem eaLoop_cost_fast : Inv.CostP σ guestCtx EaZ eaLoop ((32 + 1) * (0 + 1)) := by
  unfold eaLoop
  refine Inv.CostP.pre (P := fun s => EaZ s ∧ ∃ w : BitVec 64,
      s.locals.lookup (nm "z") = some (.val (.word w)) ∧ w.toNat ≤ (BitVec.ofNat 64 32).toNat) ?_ ?_
  · refine Divm.costP_while_inc_lowerC (I := EaZ) (fun _ h => h) (Inv.costP_of_cost ?_)
      (Spec.hoare_post eaStep_hoare (fun _ _ _ _ h => h.1))
      (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "z") true _ (by decide_cbv))
    exact cost_seq (cost_ite cost_break cost_skip) (cost_assign _ _ _)
  · intro s _ h
    obtain ⟨z, hz, hle⟩ := h
    exact ⟨⟨z, hz, hle⟩, z, hz, hle⟩

private theorem reb32_pre {P : State σ → Prop} {dst src : ExpHOL 64} :
    ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s [dst, src, cw 32] = some vs →
      ∀ callee, Copy.CopyPre vs (callEntryStateHOLFinite s callee) := by
  intro s _ _ vs hvs _
  obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3
  cases h3
  rw [ev_cw] at hc
  cases hc
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem rebSub32_pre {dst src : ExpHOL 64} :
    ∀ s : State σ, InCtx s guestCtx → EaZ s → ∀ vs,
      evs s [dst, src, .op .sub [cw 32, lv (nm "z")]] = some vs →
      ∀ callee, Copy.CopyPre vs (callEntryStateHOLFinite s callee) := by
  intro s _ ⟨z, hz, hz32⟩ vs hvs _
  obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3
  cases h3
  rw [ev_sub2 (ev_cw _ 32) (ev_lw hz)] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 32 - z, rfl, ?_⟩
  have h32 : (BitVec.ofNat 64 32).toNat = 32 := rfl
  rw [BitVec.toNat_sub_of_le (BitVec.le_def.mpr (by rw [h32]; omega)), h32]
  omega

abbrev eaTailFast : Nat :=
  1 + Bnm.RlpSmall.rebSmallPrice +
    (0 + (1 + Bnm.RlpSmall.rebSmallPrice + (0 + (0 + (0 + 0)))))

private theorem eaTail_cost_fast : Inv.CostP σ guestCtx (fun _ => True) eaTail eaTailFast := by
  unfold eaTail eaTailFast
  refine FourthConditionalCallCost.costP_decCall Bnm.RlpSmall.rlp_encode_bytes_small_cost
    reb32_pre (funSpec_true _) ?_
  intro s _ _ _ _ _ _ _ _ _ _
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_assign _ _ _))
    (fun _ _ _ _ _ => trivial) ?_
  refine FourthConditionalCallCost.costP_decCall Bnm.RlpSmall.rlp_encode_bytes_small_cost
    reb32_pre (funSpec_true _) ?_
  intro s _ _ _ _ _ _ _ _ _ _
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_assign _ _ _))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ?_)
  exact cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _) (cost_return _))

abbrev eaMidFast : Nat :=
  (32 + 1) * (0 + 1) +
    (1 + Bnm.RlpSmall.rebSmallPrice + (0 + eaTailFast))

private theorem eaMid_cost_fast : Inv.CostP σ guestCtx EaZ eaMid eaMidFast := by
  unfold eaMid eaMidFast
  refine Inv.costP_seq eaLoop_cost_fast eaLoop_hoare ?_
  refine FourthConditionalCallCost.costP_decCall Bnm.RlpSmall.rlp_encode_bytes_small_cost
    rebSub32_pre (funSpec_true _) ?_
  intro s _ _ _ _ _ _ _ _ _ _
  exact Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_assign _ _ _))
    (fun _ _ _ _ _ => trivial) eaTail_cost_fast

abbrev eaStoresFast : Nat :=
  (1 + 3 + 0) + (0 + ((1 + 3 + 0) + (0 + ((1 + 3 + 0) +
    (0 + ((1 + 3 + 0) + (0 + eaMidFast)))))))

private theorem eaStores_cost_fast : Inv.CostP σ guestCtx (fun _ => True) eaStores eaStoresFast := by
  have cSt : CalleeCost σ guestCtx (nm "st_be64") 3 := Walk.hFind23_cost (by decide_cbv)
  unfold eaStores eaStoresFast
  simp only [Nat.zero_add]
  refine Inv.costP_seq (R := fun _ => True) (Ba := 1 + 3 + 0) (Inv.costP_of_cost (cost_call (info := some (none, none)) (Bh := 0) cSt
    (by intro _ _ _ _ h; cases h))) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Ba := 1 + 3 + 0) (Inv.costP_of_cost (cost_call (info := some (none, none)) (Bh := 0) cSt
    (by intro _ _ _ _ h; cases h))) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Ba := 1 + 3 + 0) (Inv.costP_of_cost (cost_call (info := some (none, none)) (Bh := 0) cSt
    (by intro _ _ _ _ h; cases h))) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Ba := 1 + 3 + 0) (Inv.costP_of_cost (cost_call (info := some (none, none)) (Bh := 0) cSt
    (by intro _ _ _ _ h; cases h))) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv
  cases hv
  refine eaMid_cost_fast.pre ?_
  rintro t _ rfl
  exact ⟨0, lk_set_self _ _ _, by decide⟩

abbrev eaPriceFast : Nat := 1 + 20 + (0 + eaStoresFast)

theorem eaPriceFast_val : eaPriceFast = 49303 := by decide

private theorem eaBody_cost_fast : Inv.CostP σ guestCtx (fun _ => True) eaBody eaPriceFast := by
  unfold eaBody eaPriceFast
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  refine Band.costP_decCallT Bnm.RlpPutFast.rlp_encode_word_cost ?_
  intro t _ _ _ _
  exact Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_assign _ _ _))
    (fun _ _ _ _ _ => trivial) eaStores_cost_fast

theorem encode_account_cost_fast : CalleeCost σ guestCtx (nm "encode_account") eaPriceFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_encode_account hl
  exact Inv.cost_of_costP_true eaBody_cost_fast

#print axioms encode_account_cost_fast

end InitECandidate.Solver.MemSafe.MptE
