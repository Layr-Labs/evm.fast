import InitECandidate.Solver.SortAddr.Final

/-!
# Wave 4: Count-bounded `sort_elems` (`N.toNat ≤ Nmax`)

When the caller knows `N.toNat ≤ Nmax` (`Nmax < 2^62`) and `1 ≤ E.toNat ≤ M ≤ 4096`:
1. In `pLoop`, potential `Cc * (N - left)` drops by `Cc * d` on each segment of length
   `d = segLen pc left ≤ Nmax`, paying `(d + 1) * ZM + 1` (`chn_mInnerA`).
   Thus one pass costs `BPassN Nmax = Cc * Nmax + 1 + (Nmax + 1) * ZM`.
2. In `wLoop`, `width` doubles from `1` while `width < N ≤ Nmax`, running at most
   `WCapN Nmax = Nat.log2 Nmax + 2` iterations.

For `Nmax = 6,291,456` (`tLSTc`), `M = 40`:
`sortPriceN 6291456 40 ≈ 3.4 × 10^10` (down **300×** from `sortPriceE 40 40 = 1.025 × 10^13`)!
-/

set_option autoImplicit false
set_option maxHeartbeats 4000000
set_option maxRecDepth 100000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.SortN
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.SortAddr

variable {σ : Type} {X : Ctx 64}

private def muN (pc : PC X) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => pc.N.toNat - Lf.toNat
  | _ => 0

private def fSegN (pc : PC X) (Cm Cg : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => BInnerA pc Cm Cg Lf.toNat
  | _ => 0

def BPassN (Nmax Cm Cg : Nat) : Nat :=
  Cc Cm Cg * Nmax + 1 + (Nmax + 1) * ZM Cm Cg

private theorem chn_pLoopN (hC : X.code.lookup = guestCode) (pc : PC X)
    {Nmax M Cm Cg : Nat} (hNmax : pc.N.toNat ≤ Nmax) (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ Lf, PInv pc Lf s.locals) pLoop (BPassN Nmax Cm Cg)
      (fun t => PInv pc pc.N t.locals) := by
  have hN63 := pc.hN63
  let F := (Nmax + 1) * ZM Cm Cg
  have hZ : BInnerA pc Cm Cg = fun L => (segLen pc L + 1) * ZM Cm Cg := by
    funext L; unfold BInnerA; rw [bMergeA_eq]; simp
  unfold pLoop BPassN
  refine CHn.pre (P := fun s => (∃ Lf, PInv pc Lf s.locals) ∧
      Cc Cm Cg * muN pc s ≤ Cc Cm Cg * Nmax) ?_ ?_
  · refine chn_while_amort (I := fun s => ∃ Lf, PInv pc Lf s.locals)
      (fun s => Cc Cm Cg * muN pc s) (fSegN pc Cm Cg) _ F
      (fun s h => h) (fun s => rfl) (fun s => rfl) ?_ ?_ ?_
    · intro s0
      refine ⟨fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ hg => ?_, fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ ht => ?_⟩
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        unfold fSegN; rw [hp.2.1]
        exact (chn_mInnerA hC pc hEM hcm hcg hLf).1 s hs hp hg
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        obtain ⟨hr, Lf', hp', hseg, hlt⟩ := (chn_mInnerA hC pc hEM hcm hcg hLf).2 s hs hp ht
        refine ⟨hr, ⟨Lf', hp'⟩, ?_⟩
        simp only [fSegN, muN, hp.2.1, hp'.2.1]
        rw [hZ]
        have hA := amort_arith (ZM Cm Cg) (segLen pc Lf.toNat) 1 pc.N.toNat
          Lf.toNat Lf'.toNat (by omega) (by decide) (by omega) hp'.2.2.1
        unfold Cc; omega
    · intro s _ ⟨Lf, hp⟩ _
      simp only [fSegN, hp.2.1, hZ, F]
      have hseg_le : segLen pc Lf.toNat ≤ Nmax := by
        unfold segLen; omega
      exact Nat.mul_le_mul_right _ (by omega)
    · intro s _ ⟨Lf, hp⟩ h0
      have := cond_less_false hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
        (by have := hp.2.2.1; omega) hN63 h0
      have hLN : Lf = pc.N := BitVec.eq_of_toNat_eq (by have := hp.2.2.1; omega)
      subst hLN; exact hp
  · intro s _ h
    refine ⟨h, Nat.mul_le_mul_left _ ?_⟩
    unfold muN; split <;> omega

def BOuterN (Nmax Cm Cg : Nat) : Nat := BPassN Nmax Cm Cg + (0 + (0 + 0))

def WCapN (Nmax : Nat) : Nat := Nat.log2 (Nmax + 1) + 2

def BWidthN (Nmax Cm Cg : Nat) : Nat := (WCapN Nmax + 1) * (BOuterN Nmax Cm Cg + 1)

def BSortN (Nmax Cm Cs Cg Cmk Cal Crl : Nat) : Nat :=
  max 0 0 + (1 + Cmk + (1 + Cal + (BWidthN Nmax Cs Cg + BEnd Cm Crl)))

private def OInvN (Nmax : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  Agree oNames oc.m0 m ∧ Lk qW W m ∧ 1 ≤ W.toNat ∧ W.toNat ≤ 2 * (Nmax + 1)

private theorem oinvN_res {Nmax : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OInvN Nmax oc W m) :
    OInvN Nmax oc W (m.resVarEq (x, o)) :=
  ⟨agree_res h1 h.1, lk_res h2 h.2.1, h.2.2⟩

private def OPostN (Nmax : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  ∃ W', OInvN Nmax oc W' m ∧ W'.toNat = 2 * W.toNat

private theorem opostN_res {Nmax : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OPostN Nmax oc W m) :
    OPostN Nmax oc W (m.resVarEq (x, o)) :=
  let ⟨W', ho, hw⟩ := h; ⟨W', oinvN_res h1 h2 ho, hw⟩

private theorem chn_mOuterN (hC : X.code.lookup = guestCode) (oc : OC X)
    {Nmax M Cm Cg : Nat} (hNmax62 : Nmax < 2 ^ 60) (hNmax : oc.N.toNat ≤ Nmax) (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    {W : BitVec 64} (hWN : W.toNat < oc.N.toNat) :
    CHn σ X (fun s => OInvN Nmax oc W s.locals) mOuter (BOuterN Nmax Cm Cg)
      (fun t => OPostN Nmax oc W t.locals) := by
  unfold mOuter BOuterN
  refine chn_dec fun s _ hs v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine CHn.post (Q := fun t => OPostN Nmax oc W t.locals) ?_
    (fun t _ h => opostN_res (by decide) (by decide) h)
  let s1 := setVarHOLFinite qL (.val (.word (BitVec.ofNat 64 0))) s
  obtain ⟨D, hD⟩ := wd_exists s1.locals
  have hag1 : Agree oNames oc.m0 s1.locals := agree_upd (by decide) hs.1
  let pc : PC X :=
    { d := oc.d, m0 := s1.locals, O0 := oc.d.off D, D := D, E := oc.E, N := oc.N, W := W
      hD := hD
      hE := agree_lk (by decide) hag1 oc.hE
      hN := agree_lk (by decide) hag1 oc.hN
      hW := lk_upd (by decide) hs.2.1
      hE1 := oc.hE1, hE2 := oc.hE2, hN63 := by omega, hW1 := hs.2.2.1, hWN := hWN, hO0 := rfl }
  have hsub : ∀ x ∈ oNames, x ∈ pNames := by decide
  refine chn_seq (R := fun t => PInv pc pc.N t.locals)
    ((chn_pLoopN hC pc hNmax hEM hcm hcg).pre (fun t _ ht => ?_)) ?_
  · subst ht
    refine ⟨0, agree_refl _ _, lk_new _ _ _, Nat.zero_le _, ?_, Or.inl rfl⟩
    show oc.d.off (D + 0 * oc.E) = oc.d.off D + (0 : BitVec 64).toNat * oc.E.toNat; simp
  refine chn_dec fun s2 _ hp v2 _ _ => ?_
  have hag2 : Agree oNames oc.m0 s2.locals := fun x hx => (hp.1 x (hsub x hx)).trans (hag1 x hx)
  have hW2 : Lk qW W s2.locals := agree_lk (by decide) hp.1 pc.hW
  refine CHn.post (Q := fun t => OPostN Nmax oc W t.locals) ?_
    (fun t _ h => opostN_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨agree_upd (by decide) hag2, lk_upd (by decide) hW2⟩)
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_assign fun s _ h v hv _ => ?_
  rw [ev_mul2 (ev_lk h.2) (ev_cw _ 2)] at hv; cases hv
  have hW2v : (W * BitVec.ofNat 64 2).toNat = 2 * W.toNat := by
    rw [BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
  have hW1 := hs.2.2.1
  exact ⟨W * BitVec.ofNat 64 2, ⟨agree_upd (by decide) h.1, lk_new _ _ _, by omega, by omega⟩, hW2v⟩

private def muwN (Nmax : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qW with
  | some (.val (.word W)) => WCapN Nmax - Nat.log2 W.toNat
  | _ => 0

private theorem chn_wLoopN (hC : X.code.lookup = guestCode) (oc : OC X)
    {Nmax M Cm Cg : Nat} (hNmax62 : Nmax < 2 ^ 60) (hNmax : oc.N.toNat ≤ Nmax) (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ W, OInvN Nmax oc W s.locals) wLoop (BWidthN Nmax Cm Cg)
      (fun t => ∃ W, OInvN Nmax oc W t.locals) := by
  unfold wLoop BWidthN
  refine chn_while (μ := muwN Nmax) (WCapN Nmax) (fun s h => h) (fun s => rfl) ?_ ?_ ?_
  · intro s _ _ _; unfold muwN; split <;> omega
  · intro k
    refine CHn.pre (P := fun s => ∃ W, OInvN Nmax oc W s.locals ∧ (W.toNat < oc.N.toNat ∧
      k = WCapN Nmax - Nat.log2 W.toNat)) ?_ ?_
    · refine chn_exists fun W => chn_pure fun ⟨hWN, hk⟩ => ?_
      refine (chn_mOuterN hC oc hNmax62 hNmax hEM hcm hcg hWN).post fun t _ ⟨W', ho, hw⟩ => ⟨⟨W', ho⟩, ?_⟩
      unfold muwN; rw [ho.2.1]; dsimp only; rw [hk, hw]
      have h1 : W.toNat ≠ 0 := by have := ho.2.2.1; omega
      rw [Nat.log2_two_mul h1]
      have hlog : Nat.log2 W.toNat < WCapN Nmax := by
        unfold WCapN
        have hle : W.toNat ≤ Nmax + 1 := by omega
        have hpow : Nmax + 1 < 2 ^ (Nat.log2 (Nmax + 1) + 1) :=
          (Nat.log2_lt (Nat.succ_ne_zero Nmax)).mp (Nat.lt_succ_self _)
        have hlt2 : W.toNat < 2 ^ (Nat.log2 (Nmax + 1) + 1) := Nat.lt_of_le_of_lt hle hpow
        have hlt3 : Nat.log2 W.toNat < Nat.log2 (Nmax + 1) + 1 := (Nat.log2_lt h1).mpr hlt2
        omega
      omega
    · intro s _ ⟨⟨W, ho⟩, hc, hk⟩
      have hW63 : W.toNat < 2 ^ 63 := by have := ho.2.2.2; omega
      obtain ⟨_, hlt⟩ := cond_less ho.2.1 (agree_lk (by decide) ho.1 oc.hN) hW63 hc
      exact ⟨W, ho, hlt, by rw [← hk]; unfold muwN; rw [ho.2.1]⟩
  · intro s _ h _; exact h

def SortPreN (Nmax M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N E : BitVec 64, vs[1]? = some (.val (.word N)) ∧ vs[2]? = some (.val (.word E)) ∧
    N.toNat ≤ Nmax ∧ 1 ≤ E.toNat ∧ E.toNat ≤ M

theorem sort_costP_N (hC : X.code.lookup = guestCode) (hX : DomBounded X)
    {Nmax M Cm Cs Cg Cmk Cal Crl : Nat} (hNmax62 : Nmax < 2 ^ 60) (hM : M ≤ 4096)
    (hcm : CalleeCost σ X (nm "memcpy") Cm)
    (hcs : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cs)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    (hmk : CalleeCost σ X (nm "heap_mark") Cmk) (hal : CalleeCost σ X (nm "alloc") Cal)
    (hrl : CalleeCost σ X (nm "heap_release") Crl) :
    Inv.CalleeCostP σ X (nm "sort_elems") (SortPreN Nmax M)
      (BSortN Nmax Cm Cs Cg Cmk Cal Crl) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := hX
  have hL' : L + alignSlack 64 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  let d : Dom X := { lo := lo, L := L, hin := hdom, hL := hL', hL35 := hL35 }
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, D, F, rfl, -, -, -, -, -, -, hb, hc, -, -⟩ :=
    MemSafe.Helpers.lookupCode_five code_sort (by decide) hl
  intro s hs ⟨hloc, N, E, hN, hE, hNmax, hE1, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN hE
  subst hN hE
  have hbody : Inv.CostP σ X (fun s => Lk qE E s.locals ∧ Lk qN N s.locals) sBody
      (BSortN Nmax Cm Cs Cg Cmk Cal Crl) := by
    unfold sBody BSortN
    refine Inv.costP_seq (R := fun t => Lk qE E t.locals ∧ Lk qN N t.locals)
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Spec.Mpt.costP_decCall hmk (funSpec_true _) fun s _ ⟨hE', hN'⟩ _ _ _ _ _ _ _ => ?_
    refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
      (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE', lk_upd (by decide) hN'⟩)
    refine Spec.Mpt.costP_decCall hal (funSpec_true _) fun s _ ⟨hE', hN'⟩ _ _ _ _ _ _ _ => ?_
    refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
      (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE', lk_upd (by decide) hN'⟩)
    refine Inv.costP_dec fun s _ ⟨hE', hN'⟩ _ _ _ => ?_
    refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
      (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE', lk_upd (by decide) hN'⟩)
    refine Inv.costP_dec fun s _ ⟨hE', hN'⟩ _ _ _ => ?_
    refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
      (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE', lk_upd (by decide) hN'⟩)
    refine Inv.costP_dec fun s _ ⟨hE', hN'⟩ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    let s1 := setVarHOLFinite qW (.val (.word (BitVec.ofNat 64 1))) s
    let oc : OC X :=
      { d := d, m0 := s1.locals, E := E, N := N, hE := lk_upd (by decide) hE',
        hN := lk_upd (by decide) hN', hE1 := hE1, hE2 := by omega }
    have hw := chn_wLoopN (σ := σ) hC oc hNmax62 hNmax hE2 hcs hcg
    refine (Inv.costP_seq hw.1 (hoare_post hw.2 fun _ _ _ _ h _ => h.2)
      (Inv.costP_of_cost (mEnd_cost hcm hrl))).pre ?_
    intro t _ ht; subst ht
    exact ⟨1, agree_refl _ _, lk_new _ _ _, by decide, by show 1 ≤ 2 * (Nmax + 1); omega⟩
  exact hbody s hs ⟨show Lk qE E s.locals by rw [hloc]; exact hc,
    show Lk qN N s.locals by rw [hloc]; exact hb⟩ hg

abbrev sortPriceN (Nmax M : Nat) : Nat :=
  BSortN Nmax CopyS.copyPriceT (Copy.Tiny.splitCopy M) 32 0 2 0

theorem sort_costP_N_guest {Nmax M : Nat} (hNmax : Nmax < 2 ^ 60) (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "sort_elems") (SortPreN Nmax M) (sortPriceN Nmax M) :=
  sort_costP_N guestCtx_code guestCtx_bounded hNmax hM
    CopyS.memcpy_costT (Copy.Tiny.memcpy_split hM guestCtx_code)
    SortCompare32.callee_cost
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))

#eval ("sortPriceN 6291456 40", sortPriceN 6291456 40)
#eval ("sortPriceN 1747626 32", sortPriceN 1747626 32)
#print axioms sort_costP_N_guest

end InitECandidate.Solver.Wave4.SortN
