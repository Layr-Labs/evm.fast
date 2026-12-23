import InitECandidate.Solver.Tight2.HpAmort
import InitECandidate.Solver.HpAm.AswT
import InitECandidate.Solver.HpAm.RswT
import InitECandidate.Solver.MemSafe.Bal.StorageWrite
import InitECandidate.Solver.MemSafe.Inc.IcsCost

/-!
# Cut #6C — Tight `G`-typed bounds for `lst_upsert_idx(l, 40, idx)`, `bal_list_remove_idx(l, 40, idx)`,
`add_storage_write`, and `remove_storage_write` (`Tight2/Band6ListFast.lean`)

Under `G` + `L ∈ Γ, L.ty = tLSTc` (`lstE tLSTc = 40`):
- `lstW` gives `n ≤ cap` and `40 * cap ≤ heapSpanBytes = 251,658,240`, so `n ≤ 6,291,456`!
- **`lst_push_cost_G`**: `7,864,338` ticks (vs `9.66B`, `1,229×` drop; mirrors `IcsCost.lean`).
- **`upsert40_cost_G`**: `6,291,457 + 1 + 7,864,338 = 14,155,796` ticks (vs `10.52B`, **`743×` drop**!).
- **`blr40_cost_G`**: `6,291,456 + 16,394 = 6,307,850` ticks (vs `859M`, **`136×` drop**!).
- **`asw_cost_tight`**: `≈ 14.16M` ticks (vs `10.52B`, **`743×` drop**!).
- **`rsw_cost_tight`**: `≈ 6.31M` ticks (vs `859M`, **`136×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6
open InitECandidate.Solver.HpAm

variable {σ : Type}

/-! ## 1. Tight `lst_push` under `G` (`bLpFast = 7,864,338`) -/

abbrev heapSpanBytes : Nat := MemSafe.heapEnd - MemSafe.heapBase
abbrev lst40MaxN : Nat := heapSpanBytes / 40

abbrev bLpFast : Nat :=
  max (1 + 2 + ((1 + Copy.Bound.alignedCopy heapSpanBytes + 0) + (0 + 0))) 0 + 0

def LpPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj), G guestC (guestHooksR (σ := σ)) Γ s ∧ L ∈ Γ ∧ L.ty ∈ lstTys ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 (lstE L.ty)))]

def Lst40PreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj) (idx : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ L ∈ Γ ∧ L.ty = tLSTc ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 40)), .val (.word idx)]

private theorem lst_obj_size_le {p : Ptrs} {Γ : Gam} {x : Obj}
    (hord : p.Ordered) (hL : Layout guestC p Γ) (hx : x ∈ Γ) : x.size ≤ heapSpanBytes := by
  have hlive := (hL.1 x hx).2.2.2.2
  rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
  cases hreg : (guestC.ty x.ty).region <;> rw [hreg] at hlive <;>
    simp only [Region.Live, heapSpanBytes, MemSafe.heapBase, MemSafe.heapEnd, MemSafe.scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;> omega

theorem lst40_len_le {Γ : Gam} {L : Obj} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hLΓ : L ∈ Γ) (hLt : L.ty = tLSTc) :
    (lN s.memory L).toNat ≤ lst40MaxN := by
  obtain ⟨p, -, hord, hLay, -, -, -, hW⟩ := id hG
  have hLt' : L.ty ∈ lstTys := by rw [hLt]; decide
  have hlw : lstW Γ s L := lstHooks_guestR.get Γ s L hLt' (hW L hLΓ)
  obtain ⟨-, -, -, hNleC, _, x, hx, -, -, hsz⟩ := hlw
  have hxspan : x.size ≤ heapSpanBytes := lst_obj_size_le hord hLay hx
  have hE40 : lstE L.ty = 40 := by rw [hLt]; decide
  rw [hE40] at hsz
  have : 40 * (lN s.memory L).toNat ≤ heapSpanBytes := by
    have := Nat.mul_le_mul_left 40 hNleC; omega
  unfold lst40MaxN; omega

private theorem cAlloc2_b6 : CalleeCost σ guestCtx (nm "alloc") 2 :=
  CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)

theorem lst_push_cost_G :
    Inv.CalleeCostP σ guestCtx (nm "lst_push") LpPreG bLpFast := by
  have hMc := Copy.Bound.memcpy_aligned (σ := σ) (X := guestCtx) (M := heapSpanBytes) (by decide) guestCtx_code
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_lst_push (by decide) hl
  unfold lpBody bLpFast
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, Γ, L, hG, hLΓ, hLt, hvs⟩ v1 hv1 -
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  obtain ⟨p, hp, hord, hLay, -, -, -, hW⟩ := id hG
  have hlw : lstW Γ s L := lstHooks_guestR.get Γ s L hLt (hW L hLΓ)
  obtain ⟨-, -, -, hNleC, _, x, hx, hxb, _, hsz⟩ := hlw
  have hxspan : x.size ≤ heapSpanBytes := lst_obj_size_le hord hLay hx
  have hxal : x.base.toNat % 8 = 0 := (hLay.1 x hx).1
  have hl_lk : s.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz_lk : s.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
    rw [hloc]; exact hB
  have hv1' : v1 = .val (.word (lN s.memory L)) :=
    lp_ev_ld (ev_add2 (lp_ev_lv hl_lk) (ev_cw s 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s1 _ hs1 v2 hv2 _ => ?_
  subst hs1
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  unfold lpGrow
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cAlloc2_b6)
    (fun _ _ _ _ _ _ => trivial) (allocSpec_alloc guestCtx_code) ?_
  intro s2 _ ⟨hs2, _⟩ vsa hvsa cala va sta hAs _ hsha
  subst hs2
  obtain ⟨na, rm, rfl, hna, hnil⟩ := evs_cons_inv hvsa
  rw [evs_nil] at hnil; cases hnil
  have hnaW : ∃ w : BitVec 64, na = .val (.word w) := by
    have hl_esz : (setVarHOLFinite (nm "cap") v2 (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s)).locals.lookup (nm "esz") =
        some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz_lk
    have hv2' : v2 = .val (.word (lC s.memory L)) := by
      have hl_s1 : (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s).locals.lookup (nm "l") =
          some (.val (.word L.base)) := by rw [lk_set_ne _ _ (by decide)]; exact hl_lk
      exact lp_ev_ld (ev_add2 (lp_ev_lv hl_s1) (ev_cw _ 16)) hv2
    subst hv2'
    have hmul1 := ev_mul2 (lp_ev_lv hl_esz) (lp_ev_lv (lk_set_self _ _ _))
    have hmul2 := ev_mul2 hmul1 (ev_cw _ 2)
    rw [hmul2] at hna; cases hna; exact ⟨_, rfl⟩
  obtain ⟨wa, rfl⟩ := hnaW
  have hpe : ptrsOf (callEntryStateHOLFinite _ cala) = some p := (Frames.ptrsOf_congr rfl).trans hp
  obtain ⟨hmA, -, _, -, -, -, hretA⟩ := hAs (by simp [Good]) wa p rfl hpe hord
  obtain ⟨np, rfl, hnpal, -⟩ := hretA va rfl
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_store _ _)))
  refine Inv.costP_callD hMc ?_
  rintro u _ rfl vsm hvsm calm
  obtain ⟨m1, rm1, rfl, hm1, hrm1⟩ := evs_cons_inv hvsm
  obtain ⟨m2, rm2, rfl, hm2, hrm2⟩ := evs_cons_inv hrm1
  obtain ⟨m3, rm3, rfl, hm3, hrm3⟩ := evs_cons_inv hrm2
  rw [evs_nil] at hrm3; cases hrm3
  rw [ev_lv, lk_set_self] at hm1; cases hm1
  have hu_l : (setVarHOLFinite (nm "np") (.val (.word np)) { sta with locals := (setVarHOLFinite (nm "cap") v2
      (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s)).locals }).locals.lookup (nm "l") =
      some (.val (.word L.base)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl_lk
  have hm2' : m2 = .val (.word (lP s.memory L)) := by
    have h := lp_ev_ld (ev_add2 (lp_ev_lv hu_l) (ev_cw _ 0)) hm2
    simpa [lP, Obj.cell, hmA, setVarHOLFinite, callEntryStateHOLFinite] using h
  subst hm2'
  have hu_esz : (setVarHOLFinite (nm "np") (.val (.word np)) { sta with locals := (setVarHOLFinite (nm "cap") v2
      (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s)).locals }).locals.lookup (nm "esz") =
      some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz_lk
  have hu_n : (setVarHOLFinite (nm "np") (.val (.word np)) { sta with locals := (setVarHOLFinite (nm "cap") v2
      (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s)).locals }).locals.lookup (nm "n") =
      some (.val (.word (lN s.memory L))) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hm3' := ev_mul2 (lp_ev_lv hu_esz) (lp_ev_lv hu_n)
  rw [hm3'] at hm3; cases hm3
  refine ⟨np, lP s.memory L, BitVec.ofNat 64 (lstE L.ty) * lN s.memory L, rfl, hnpal, by rw [← hxb]; exact hxal, ?_⟩
  have hE64 : lstE L.ty < 2 ^ 64 := by have := lstE_pos L.ty hLt; omega
  have hmulLe : lstE L.ty * (lN s.memory L).toNat ≤ heapSpanBytes := by
    have : lstE L.ty * (lN s.memory L).toNat ≤ lstE L.ty * (lC s.memory L).toNat :=
      Nat.mul_le_mul_left _ hNleC
    omega
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hE64,
    Nat.mod_eq_of_lt (by unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hmulLe; omega)]
  exact hmulLe

/-! ## 2. Tight `lst_upsert_idx(l, 40, idx)` under `Lst40PreG` (`14,155,796` ticks, 743× drop) -/

abbrev bUpsert40G : Nat := (lst40MaxN + 1) * (0 + 1) + (1 + bLpFast + 0)

private theorem upsertLoopBody_pure (s : State σ) :
    (evaluateHOLFiniteState s upsertLoopBody).2.memory = s.memory ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.globals = s.globals ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.memaddrs = s.memaddrs ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.be = s.be := by
  unfold upsertLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases h1 : evaluateHOLFiniteState s (.ite _ (.return _) .skip) with
  | mk r1 t1 =>
    have hp1 : t1.memory = s.memory ∧ t1.globals = s.globals ∧ t1.memaddrs = s.memaddrs ∧ t1.be = s.be := by
      rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
      split at h1
      · split at h1
        · rw [evaluateHOLFiniteState_skip] at h1; cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
        · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
          split at h1
          · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
          · split at h1 <;> (cases h1; exact ⟨rfl, rfl, rfl, rfl⟩)
      · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
    cases r1 with
    | none =>
      dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · exact hp1
      · split <;> exact hp1
    | some _ => exact hp1

theorem upsert40_cost_G :
    Inv.CalleeCostP σ guestCtx (nm "lst_upsert_idx") Lst40PreG bUpsert40G := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hKeepN : keepsB (nm "n") upsertLoopBody = true := by decide_cbv
  have hKeepL : keepsB (nm "l") upsertLoopBody = true := by decide_cbv
  have hKeepEsz : keepsB (nm "esz") upsertLoopBody = true := by decide_cbv
  have hStepI : stepsB (nm "i") true upsertLoopBody = true := by decide_cbv
  have hBody0 : Cost σ guestCtx upsertLoopBody 0 := by
    unfold upsertLoopBody
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) := by rw [hloc]; exact hB
  have hNle : (lN s0.memory L).toNat ≤ lst40MaxN := lst40_len_le hG0 hLΓ hLt
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) upsertBody bUpsert40G from H s0 hs0 rfl hg0
  unfold upsertBody bUpsert40G
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
  subst s2
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  let InvU : State σ → Prop := fun u =>
    u.memory = s0.memory ∧ u.globals = s0.globals ∧ u.memaddrs = s0.memaddrs ∧ u.be = s0.be ∧
    u.locals.lookup (nm "l") = some (.val (.word L.base)) ∧
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μU : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  have hInit : InvU (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0))) := by
    refine ⟨rfl, rfl, rfl, rfl, ?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hStepInv : ∀ u, InCtx u guestCtx → InvU u ∧ CondTrue u upsertCond →
      Completes u upsertLoopBody →
      InvU (evaluateHOLFiniteState u upsertLoopBody).2 := by
    intro u _ ⟨⟨hm, hgl, hma, hbe, hl, hesz, hn, iv, hiv, hi⟩, hc⟩ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
    have hp := upsertLoopBody_pure u
    have hex : LoopExit (evaluateHOLFiniteState u upsertLoopBody).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
    refine ⟨hp.1.trans hm, hp.2.1.trans hgl, hp.2.2.1.trans hma, hp.2.2.2.trans hbe,
      (keepsB_sound (nm "l") upsertLoopBody hKeepL u hex).trans hl,
      (keepsB_sound (nm "esz") upsertLoopBody hKeepEsz u hex).trans hesz,
      (keepsB_sound (nm "n") upsertLoopBody hKeepN u hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  refine Inv.costP_seq (R := InvU) ?_ ?_ ?_
  · refine (Inv.costP_while (I := InvU) μU lst40MaxN (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost hBody0) ?_ ?_ ?_).pre (fun t _ ht => ht ▸ hInit)
    · intro u hu h _ hcomp; exact hStepInv u hu h hcomp
    · intro u _ ⟨_, _, _, _, _, _, _, iv, _, hi⟩ _
      simp only [μU, hi]; omega
    · intro k u _ ⟨⟨_, _, _, _, _, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
      rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
      have hlt : iv.toNat < (lN s0.memory L).toNat :=
        hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
          (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
      have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
      have hadd : (iv + 1).toNat = iv.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
      simp only [μU, hi] at hk
      simp only [μU, hi', stepFun, if_true, hadd]; omega
  · refine hoare_pre (hoare_while (I := InvU) (fun _ h => h) ?_ (fun _ _ h _ _ => h))
      (fun t _ ht => ht ▸ hInit)
    intro u hu ⟨hI, hc⟩ ht
    refine ⟨fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inl hr),
      fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inr hr),
      fun hr => by
        exfalso
        have : (evaluateHOLFiniteState u upsertLoopBody).1 ≠ some .break := by
          unfold upsertLoopBody
          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          cases h1 : evaluateHOLFiniteState u (.ite _ (.return _) .skip) with
          | mk r1 t1 =>
            have hnb1 : r1 ≠ some .break := by
              rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
              split at h1
              · split at h1
                · rw [evaluateHOLFiniteState_skip] at h1; cases h1; simp
                · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
                  split at h1
                  · cases h1; simp
                  · split at h1 <;> (cases h1; simp)
              · cases h1; simp
            cases r1 with
            | none =>
              dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              split
              · simp
              · split <;> simp
            | some rv => simpa using hnb1
        exact this hr,
      fun _ hreq h => by rw [hreq] at h; cases h⟩
  · refine Band.costP_decCall (lst_push_cost_G (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
    intro u _ ⟨hm, hgl, hma, hbe, hl, hesz, _⟩ vs' hvs' cal'
    rw [evs_cons (lp_ev_lv hl) (evs_cons (lp_ev_lv hesz) evs_nil)] at hvs'; cases hvs'
    refine ⟨Γ, L, Struct.G_congr (s := s0) hH hm hgl hma hbe hG0, hLΓ, by rw [hLt]; decide, ?_⟩
    have hE40 : lstE L.ty = 40 := by rw [hLt]; decide
    rw [hE40]

/-! ## 3. Tight `bal_list_remove_idx(l, 40, idx)` under `Lst40PreG` (`6,307,850` ticks, 136× drop) -/

abbrev bBlr40G : Nat := lst40MaxN * (0 + 1) + (BalR.blrB + 1) + 0

theorem blr40_cost_G :
    Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") Lst40PreG bBlr40G := by
  have hKeepEsz : keepsB (nm "esz") BalR.blrLB = true := by decide_cbv
  have hKeepN : keepsB (nm "n") BalR.blrLB = true := by decide_cbv
  have hStepI : stepsB (nm "i") true BalR.blrLB = true := by decide_cbv
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three BalR.code_blr (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) := by rw [hloc]; exact hB
  have hNle : (lN s0.memory L).toNat ≤ lst40MaxN := lst40_len_le hG0 hLΓ hLt
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) BalR.blrBody bBlr40G from H s0 hs0 rfl hg0
  rw [BalR.e_blr]
  unfold bBlr40G
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  have hKeepP : keepsB (nm "p") BalR.blrLB = true := by decide_cbv
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  have hv2' : v2 = .val (.word (lP s0.memory L)) := by
    have hl2 : (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0).locals.lookup (nm "l") =
        some (.val (.word L.base)) := (lk_set_ne _ _ (by decide)).trans hl0
    exact lp_ev_ld (ev_add2 (lp_ev_lv hl2) (ev_cw _ 0)) hv2
  subst hv2'
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  let InvB : State σ → Prop := fun u =>
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) ∧
    u.locals.lookup (nm "p") = some (.val (.word (lP s0.memory L))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μB : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  refine (BalR.costP_while_split (I := InvB) (Bc := 0) (Be := BalR.blrB) μB lst40MaxN
    (fun _ h => h) (fun _ => rfl)
    (fun s hs _ _ hcomp => by simpa using BalR.blr_lb_cont_zero hs hcomp)
    ((BalR.blr_lb_cost (E := BitVec.ofNat 64 40) (P := lP s0.memory L) (by decide)).pre
      fun u _ ⟨⟨hesz, hp, _, iv, _, hi⟩, hc⟩ => ⟨⟨hesz, hp, iv, hi⟩, hc⟩)
    ?_ ?_ ?_).pre ?_
  · intro u _ ⟨⟨hesz, hp, hn, iv, hiv, hi⟩, hc⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
    have hex : LoopExit (evaluateHOLFiniteState (decClockHOLFinite u) BalR.blrLB).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
    exact ⟨(keepsB_sound (nm "esz") BalR.blrLB hKeepEsz _ hex).trans hesz,
      (keepsB_sound (nm "p") BalR.blrLB hKeepP _ hex).trans hp,
      (keepsB_sound (nm "n") BalR.blrLB hKeepN _ hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  · intro u _ ⟨_, _, _, iv, _, hi⟩ _
    simp only [μB, hi]; omega
  · intro k u _ ⟨⟨_, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
    simp only [μB, hi] at hk
    simp only [μB, hi', stepFun, if_true, hadd]; omega
  · rintro t _ rfl
    refine ⟨?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _

/-! ## 4. Tight `add_storage_write` (`bAswTight ≈ 14.16M`) & `remove_storage_write` (`bRswTight ≈ 6.31M`) -/

abbrev bAswTight : Nat :=
  1 + bEnsT + (1 + Htab.bGetFast + (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0 + (1 + bUpsert40G + 0)))

abbrev bRswTight : Nat :=
  1 + Htab.bGetFast + (max 0 0 + (1 + Htab.bGetFast + (max 0 0 +
    ((1 + bBlr40G + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)))))

theorem asw_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "add_storage_write") AswPreT bAswTight := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_asw hl
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, hpre⟩ hg0
  have hl' := hl
  obtain ⟨-, -, A', B', C', D', rfl, sa, sb, sc, sd, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_add_storage_write (by decide) (by rw [← guestCtx_code]; exact hl')
  obtain ⟨ADDR, SLOT, IDX, A, B, C, D, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey, hkey2⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hBS : BS s0 Γ0 p0 ADDR [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32) s0 := by
    refine ⟨hla0, ?_, Γ0, Struct.trk_refl hG0 hp0, rfl, hkey, hkey2⟩
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl
    · rw [hloc]; exact hB
    · rw [hloc]; exact hC
    · rw [hloc]; exact hD
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) aswBody bAswTight from H s0 hs0 rfl hg0
  unfold aswBody bAswTight
  -- 1. ad = bal_ensure_account(addr)
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_bal_ensure_account (σ := σ)))
      (FunSpec.and (Frames.funSpec_dom _) (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp)
        (f := nm "bal_ensure_account") (by decide_cbv)))) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1; cases hvs1
    exact ⟨Γ0, p0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0, (Frames.ptrsOf_congr rfl).trans hp0,
      ADDR, rfl, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩
  intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hRel, ⟨hd, hbe⟩, hgw⟩ _ hsh
  rcases hs.symm with rfl
  obtain ⟨AD, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1; cases hvs1
  have hz := bs_ea hG0 hp0 hT0 hT0t hbal
    (Xs := [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)), (nm "new_value", wv [A, B, C, D])])
    (by
      intro p hp
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
      rcases hp with rfl | rfl | rfl
      · exact ⟨(by decide : nm "slot" ≠ nm "ad"), (by decide : nm "slot" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "idx" ≠ nm "ad"), (by decide : nm "idx" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "new_value" ≠ nm "ad"), (by decide : nm "new_value" ≠ nm "e")⟩)
    (KP := fun Γ => SrcKey Γ SLOT 32 tHTl32) (fun _ _ h hk => srcKey_ext h hk) hBS hRel hgw hd hbe
  set u := setVarHOLFinite (nm "ad") (.val (.word AD)) { st1 with locals := s0.locals } with hu
  obtain ⟨hla, hXl, hlad, Γ1, hT1, hb, hkey0, hkeyS, o, ho, hob, hot⟩ := hz
  have hsl : u.locals.lookup (nm "slot") = some (.val (.word SLOT)) := hXl _ (List.mem_cons_self ..)
  have hix : u.locals.lookup (nm "idx") = some (.val (.word IDX)) := hXl _ (List.mem_cons_of_mem _ (List.mem_cons_self ..))
  have hnv : u.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) :=
    hXl _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
  -- 2. t = ad[0]: a `tHTl32` table of `Γ1`
  refine Inv.costP_dec fun u' _ hu' v hv _ => ?_
  rcases hu' with rfl
  have hv' := lp_ev_ld (ev_add2 (lp_ev_lv hlad) (ev_cw _ 0)) hv
  have hT1' := hT1
  obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := hT1'
  have hGT' := hGT
  obtain ⟨qT, hqT, hordT, hLayT, hFlT, -⟩ := hGT
  rw [hpT] at hqT; cases hqT
  have hsz : 8 * 0 + 8 ≤ o.size := by
    have := (hLayT.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFlT o ho 0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl] at hfit
  have hs0' : adTy.slot 0 = .ptr tHTl32 := by decide
  rw [hs0'] at hfit
  obtain ⟨T1, hT1m, hT1b, hT1t⟩ := hfit
  have hcell : o.cell 0 = AD + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hob]
  rw [hcell] at hT1b; rw [← hT1b] at hv'; subst hv'
  set u2 := setVarHOLFinite (nm "t") (.val (.word T1.base)) u with hu2
  have hG2 : G guestC (guestHooksR (σ := σ)) Γ1 u2 := Struct.G_congr (s := u) hH rfl rfl rfl rfl hGT'
  have hp2 : ptrsOf u2 = some pT := (Frames.ptrsOf_congr rfl).trans hpT
  have htl2 : u2.locals.lookup (nm "t") = some (.val (.word T1.base)) := lk_set_self _ _ _
  have hsl2 : u2.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl
  have hix2 : u2.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix
  have hnv2 : u2.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv
  have hko : hkOf T1.ty = .tab := by rw [hT1t]; exact hkOf_of_tab (by decide)
  -- 3. m = htab_get(t, slot) (fast + fits)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) guestCtx_code) (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide))) ?_
  · intro s _ hs vs3 hvs3 cal3
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv htl2) (evs_cons (lp_ev_lv hsl2) evs_nil)] at hvs3; cases hvs3
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG2) hT1m rfl hko
  intro s _ hs vs3 hvs3 cal3 v3 st3 ⟨⟨hm3, hgl3, hd3, hbe3, _⟩, hFit3⟩ _ hsh3
  rcases hs.symm with rfl
  rw [evs_cons (lp_ev_lv htl2) (evs_cons (lp_ev_lv hsl2) evs_nil)] at hvs3; cases hvs3
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh3; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a2, b2], _ =>
  have hgs3 : st3.globals = u2.globals := AllocImpl.hfm_ext (funext hgl3)
  have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u2 cal3) :=
    Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG2
  set u3 := setVarHOLFinite (nm "m") (wv [a2, b2]) { st3 with locals := u2.locals } with hu3
  have hG3 : G guestC (guestHooksR (σ := σ)) Γ1 u3 := Struct.G_congr (s := u2) hH hm3 hgs3 hd3 hbe3 hG2
  have hp3 : ptrsOf u3 = some pT := (Frames.ptrsOf_congr hgs3).trans hp2
  have hT3 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ1 u3 :=
    Struct.trk_congr hH hT1 hm3 hgs3 hd3 hbe3
  have htl3 : u3.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl2
  have hsl3 : u3.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl2
  have hix3 : u3.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix2
  have hnv3 : u3.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv2
  -- 4. l = 0
  refine Inv.costP_dec fun u4 _ hu4 v4 hv4 _ => ?_
  rcases hu4 with rfl
  rw [ev_cw] at hv4; cases hv4
  set u4 := setVarHOLFinite (nm "l") (.val (.word (BitVec.ofNat 64 0))) u3 with hu4
  have hG4 : G guestC (guestHooksR (σ := σ)) Γ1 u4 := Struct.G_congr (s := u3) hH rfl rfl rfl rfl hG3
  have hp4 : ptrsOf u4 = some pT := (Frames.ptrsOf_congr rfl).trans hp3
  have htl4 : u4.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl3
  have hsl4 : u4.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl3
  have hix4 : u4.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix3
  have hnv4 : u4.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv3
  have hl4 : u4.locals.lookup (nm "l") = some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  have hm4 : u4.locals.lookup (nm "m") = some (wv [a2, b2]) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hSwM : SwM s0 Γ0 p0 SLOT IDX A B C D T1.base a2 b2 Γ1 u4 := by
    refine ⟨hsl4, hix4, hnv4, htl4, hm4, hl4, Struct.trk_congr hH hT3 rfl rfl rfl rfl, ?_, hkeyS,
      ⟨T1, hT1m, rfl, hT1t⟩, fun ha0 => ?_⟩
    · show st3.globals.lookup (nm "bal_accounts") = _; rw [hgs3]; exact hb
    · have hf := hFit3 Γ1 hGe2 T1.base SLOT rfl ⟨T1, hT1m, rfl, hT1t⟩ _ rfl a2 b2 rfl ha0
      have hvk : valK tHTl32 = .ptr tLSTc := by decide
      rw [hvk] at hf; exact hf
  -- 5. `if m.0 == 0 { l = lst_new(40, 2); htab_set(t, slot, l) } else { l = m.1 }` preserves `SwC`!
  refine Inv.costP_seq (R := SwC s0 Γ0 p0 IDX A B C D) ?_ ?_ ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost (cost_assign _ _ _))
    refine Inv.costP_seq (R := fun t => HeapFresh u4 pT t ∧
        t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
        t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
        ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
      (Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new)
        (fun _ _ _ _ _ _ => trivial) (by intro _ _ _ _ h; cases h)) ?_ ?_
    · refine hoare_post (Q := fun r t => r = none ∧ HeapFresh u4 pT t ∧
          t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
          t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
        (hoare_callA heapFresh_lst_new fun s _ ⟨hs, _⟩ vs' hvs' cal v' st hSpec _ hval => ?_)
        (fun _ _ _ _ h _ => h.2)
      rcases hs.symm with rfl
      obtain ⟨wl, rfl⟩ := valid_word hl4 hval
      rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'; cases hvs'
      have hhf := hSpec _ _ rfl pT ((Frames.ptrsOf_congr rfl).trans hp4) hordT _ rfl
      exact ⟨rfl, heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl)) { st with locals := u4.locals })
          rfl rfl rfl rfl (heapFresh_trans (heapFresh_refl hp4 hordT) hp4 hhf),
        (lk_set_ne _ _ (by decide)).trans htl4, (lk_set_ne _ _ (by decide)).trans hsl4,
        wl, lk_set_self _ _ _⟩
    refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
    intro s _ ⟨hhf, htl, hsl', wl, hll⟩ vs' hvs' cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [lp_ev_lv htl] at ha1; rw [lp_ev_lv hsl'] at ha2; rw [lp_ev_lv hll] at ha3
    cases ha1; cases ha2; cases ha3
    have hGs : G guestC (guestHooksR (σ := σ)) Γ1 s := heapFresh_G hG4 hp4 hhf
    exact Htab.newLeafPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hGs) hT1m rfl hko
  · -- Hoare post `SwC` for the `if` (reuses `Bal.sw_new`!)
    refine hoare_ite ?_ ?_
    · exact hoare_post (hoare_pre (Bal.sw_new hord0 hL0) (fun s _ ⟨hs, _⟩ => ⟨Γ1, hs ▸ hSwM⟩))
        (fun _ _ _ _ h _ => h.2)
    · refine Spec.hoare_assign fun s _ ⟨hs, hce⟩ v hv _ => ?_
      subst s
      have ha0 : a2 ≠ 0 := by
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hce
        rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 0) (by simp)] at hx; cases hx
        rw [ev_cw] at hy; cases hy
        intro h0; subst h0; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
      have hv' : v = .val (.word b2) := by
        have := ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 1) (by simp)
        rw [this] at hv; exact (Option.some.inj hv).symm
      subst hv'
      obtain ⟨L, hL, hLb, hLt⟩ := hSwM.2.2.2.2.2.2.2.2.2.2 ha0
      intro _
      exact ⟨(lk_set_ne _ _ (by decide)).trans hix4, (lk_set_ne _ _ (by decide)).trans hnv4,
        Γ1, b2, lk_set_self _ _ _, Struct.trk_congr hH hSwM.2.2.2.2.2.2.1 rfl rfl rfl rfl,
        hSwM.2.2.2.2.2.2.2.1, L, hL, hLb, hLt⟩
  -- 6. e = lst_upsert_idx(l, 40, idx) (tight under `G + L : tLSTc`!)
  refine Band.costP_decCall (upsert40_cost_G (σ := σ)) ?_ (funSpec_true _) ?_
  · intro s _ ⟨hix', _, Γ', LB, hll', hT', _, L, hL', hLb', hLt'⟩ vs' hvs' cal'
    rw [evs_cons (lp_ev_lv hll') (evs_cons (ev_cw _ 40) (evs_cons (lp_ev_lv hix') evs_nil))] at hvs'
    cases hvs'
    exact ⟨Γ', L, IDX, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT'), hL', hLt', by rw [hLb']⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

theorem rsTail_cost_tight {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {a2 b2 TB SLOT IDX : BitVec 64} :
    Inv.CostP σ guestCtx (RsT s0 Γ0 p0 a2 b2 TB SLOT IDX) rsTail
      ((1 + bBlr40G + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  unfold rsTail
  refine Inv.costP_seq (R := RsA s0 Γ0 p0 TB SLOT) ?_ ?_ ?_
  · refine Inv.costP_callD (blr40_cost_G (σ := σ)) ?_
    rintro s _ ⟨hsl, _, _, hli, Γ, hT, _, _, L, hL, hLb, hLt⟩ vs hvs cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 1) (by simp)] at ha1; cases ha1
    rw [ev_cw] at ha2; cases ha2
    rw [Mpt.Leaves.ev_lv' hli] at ha3; cases ha3
    exact ⟨Γ, L, IDX, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT), hL, hLt, by rw [hLb]; rfl⟩
  · refine hoare_post (Q := fun r t => r = none ∧ RsA s0 Γ0 p0 TB SLOT t) ?_ (fun _ _ _ _ h _ => h.2)
    refine hoare_callD (FunSpec.and (sumRel_fun (sumSpec_bal_list_remove_idx (σ := σ) (X := guestCtx)
      (H := guestHooksR) hF lstHooks_guestR)) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp) (f := nm "bal_list_remove_idx")
        (by decide_cbv)))) ?_
    rintro s hs ⟨hsl, hlt, hls, hli, Γ, hT, hb, ⟨T', hT', hT'b, hT't⟩, L, hL, hLb, hLt⟩ vs hvs callee v st
      ⟨hS, ⟨hd, hbe⟩, hgw⟩ hst
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 1) (by simp)] at ha1; cases ha1
    rw [ev_cw] at ha2; cases ha2
    rw [Mpt.Leaves.ev_lv' hli] at ha3; cases ha3
    have hT0 := hT
    obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := hT0
    obtain ⟨qT, hqT, hordT, hLayT, -⟩ := hGT
    rw [hpT] at hqT; cases hqT
    obtain ⟨Γ1, pp, pp', hc, -, hT2⟩ := call_cs hH hT hord0 hL0 (sg := luSig) (Pre := LuPre)
      (PW' := fun _ _ Γ a => BalLaPW Γ a) (Q := fun _ _ _ _ _ _ => True)
      (vs := [.val (.word b2), .val (.word (BitVec.ofNat 64 40)), .val (.word IDX)])
      (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
      ⟨pT, hpT, argsOK_any3⟩
      ⟨L, hL, by rw [hLt]; decide, IDX, by rw [← hLb, hLt]; rfl⟩ (fun g _ => by simp [luSig])
      (fun y hy => absurd hy argCells_any3)
      (fun y hpc hpw => pw_of_la hord0 hL0 hT hpc hpw) hd hbe
    obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc.2.2.2.1 T' hT'
    exact ⟨rfl, Γ1, Struct.trk_congr hH hT2 rfl rfl rfl rfl, hlt, hls,
      T1, hT1, hT1b.trans hT'b, hT1t.trans hT't⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_callD (Htab.htab_del_cost_fast (σ := σ)) ?_
  intro s _ ⟨⟨Γ, hT, htl, hsl, T', hT', hT'b, hT't⟩, _⟩ vs hvs cal
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [lp_ev_lv htl] at ha1; rw [lp_ev_lv hsl] at ha2; cases ha1; cases ha2
  exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
    (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)) hT' hT'b
    (by rw [hT't]; exact hkOf_of_tab (by decide))

theorem rsMid_cost_tight {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {TB SLOT IDX : BitVec 64} :
    Inv.CostP σ guestCtx (RsM s0 Γ0 p0 TB SLOT IDX) rsMid
      (1 + Htab.bGetFast + (max 0 0 + ((1 + bBlr40G + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)))) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  unfold rsMid
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide))) ?_
  · intro s _ ⟨htl, hls, hli, Γ, hT, hb, T', hT', hT'b, hT't⟩ vs hvs cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [Mpt.Leaves.ev_lv' htl] at ha1; rw [Mpt.Leaves.ev_lv' hls] at ha2; cases ha1; cases ha2
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)) hT' hT'b
      (by rw [hT't]; exact hkOf_of_tab (by decide))
  intro s _ hs vs hvs callee v st ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ _ hsh
  obtain ⟨htl, hls, hli, Γ, hT, hb, T', hT', hT'b, hT't⟩ := hs
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [Mpt.Leaves.ev_lv' htl] at ha1; cases ha1
  rw [Mpt.Leaves.ev_lv' hls] at ha2; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a2, b2], _ =>
  have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hgl)
  have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)
  set u3 := setVarHOLFinite (nm "sl") (wv [a2, b2]) { st with locals := s.locals } with hu3
  have hT3 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ u3 :=
    Struct.trk_congr hH hT hm hgs hd hbe
  have hsl : u3.locals.lookup (nm "sl") = some (wv [a2, b2]) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t = u3 ∧ a2 ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) ?_
    refine Spec.hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
    subst ht
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 0) (by simp)] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    refine ⟨rfl, fun h0' => ?_⟩
    subst h0'; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Inv.CostP.pre (rsTail_cost_tight hG0 hp0 (a2 := a2) (b2 := b2) (TB := TB) (SLOT := SLOT) (IDX := IDX)) ?_
  rintro t _ ⟨rfl, ha0⟩
  have hfit := hFit Γ hGe TB SLOT rfl ⟨T', hT', hT'b, hT't⟩ _ rfl a2 b2 rfl ha0
  have hvk : valK tHTl32 = .ptr tLSTc := by decide
  rw [hvk] at hfit
  obtain ⟨L, hL, hLb, hLt⟩ := hfit
  refine ⟨hsl, (lk_set_ne _ _ (by decide)).trans htl, (lk_set_ne _ _ (by decide)).trans hls,
    (lk_set_ne _ _ (by decide)).trans hli, Γ, hT3, ?_, ⟨T', hT', hT'b, hT't⟩, L, hL, hLb, hLt⟩
  show st.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
  rw [hgs]; exact hb

theorem rsw_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "remove_storage_write") RswPreT bRswTight := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, C', rfl, sa, sb, sc, hA, hB, hC⟩ :=
    Spec.lookupCode_three code_remove_storage_write (by decide) (by decide) (by decide) hl'
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, ADDR, SLOT, IDX, hvs, ⟨T0, hT0, hT0t, hbal⟩⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hla : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hls : s0.locals.lookup (nm "slot") = some (.val (.word SLOT)) := by rw [hloc]; exact hB
  have hli : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) rsBody bRswTight from H s0 hs0 rfl hg0
  unfold rsBody bRswTight
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) (funSpec_get_fits (σ := σ) (th := tHTd20) (by decide))) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    unfold gBal at ha1; rw [Spec.ev_gv, hbal'] at ha1; cases ha1
    rw [Mpt.Leaves.ev_lv' hla] at ha2; cases ha2
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0) hT0 rfl (by rw [hT0t]; exact hkOf_of_tab (by decide))
  intro s _ hs vs1 hvs1 callee1 v1 st1 ⟨⟨hm1, hgl1, hd1, hbe1, _⟩, hFit1⟩ _ hsh1
  rcases hs.symm with rfl
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  unfold gBal at ha1; rw [Spec.ev_gv, hbal'] at ha1; cases ha1
  rw [Mpt.Leaves.ev_lv' hla] at ha2; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh1; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a1', b1'], _ =>
  have hgs1 : st1.globals = s0.globals := AllocImpl.hfm_ext (funext hgl1)
  have hGe0 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 callee1) :=
    Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0
  set u1 := setVarHOLFinite (nm "m") (wv [a1', b1']) { st1 with locals := s0.locals } with hu1
  have hT1 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ0 u1 :=
    Struct.trk_congr hH (Struct.trk_refl hG0 hp0) hm1 hgs1 hd1 hbe1
  have he1 : u1.locals.lookup (nm "m") = some (wv [a1', b1']) := lk_set_self _ _ _
  have hls1 : u1.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hls
  have hli1 : u1.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hli
  refine Inv.costP_seq (R := fun t => t = u1 ∧ a1' ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) ?_
    refine Spec.hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
    subst ht
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
    rw [ev_rfield_wv (ws := [a1', b1']) (by rw [ev_lv]; exact he1) (i := 0) (by simp)] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    refine ⟨rfl, fun h0' => ?_⟩
    subst h0'; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Inv.costP_dec fun u' _ ⟨hu', ha10⟩ v hv _ => ?_
  rcases hu' with rfl
  have hfit1 := hFit1 Γ0 hGe0 T0.base ADDR rfl ⟨T0, hT0, rfl, hT0t⟩ _ rfl a1' b1' rfl ha10
  have hvk1 : valK tHTd20 = .ptr tAD := by decide
  rw [hvk1] at hfit1
  obtain ⟨o, ho, hob, hot⟩ := hfit1
  have hv' : v = .val (.word (MemSafe.rd u1.memory (b1' + BitVec.ofNat 64 0))) := by
    have hld := ev_rfield_wv (ws := [a1', b1']) (by rw [ev_lv]; exact he1) (i := 1) (by simp)
    exact lp_ev_ld (ev_add2 hld (ev_cw _ 0)) hv
  have hG1 := Struct.trk_G hT1
  obtain ⟨q1, hq1, hord1, hLay1, hFl1, -⟩ := hG1
  have hsz : 8 * 0 + 8 ≤ o.size := by
    have := (hLay1.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit2 := hFl1 o ho 0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl] at hfit2
  have hs0' : adTy.slot 0 = .ptr tHTl32 := by decide
  rw [hs0'] at hfit2
  obtain ⟨T1, hT1m, hT1b, hT1t⟩ := hfit2
  have hcell : o.cell 0 = b1' + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hob]
  rw [hcell] at hT1b; rw [← hT1b] at hv'; subst hv'
  refine Inv.CostP.pre (rsMid_cost_tight hG0 hp0 (TB := T1.base) (SLOT := SLOT) (IDX := IDX)) ?_
  rintro t _ rfl
  refine ⟨lk_set_self _ _ _, (lk_set_ne _ _ (by decide)).trans hls1, (lk_set_ne _ _ (by decide)).trans hli1,
    Γ0, Struct.trk_congr hH hT1 rfl rfl rfl rfl, ?_, T1, hT1m, rfl, hT1t⟩
  show st1.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
  rw [hgs1]

end InitECandidate.Solver.Tight2
