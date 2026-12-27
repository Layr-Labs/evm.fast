import InitECandidate.Solver.MemSafe.PtC.S4
import InitECandidate.Solver.MemSafe.PtC.ShardsSome

/-!
# PtC: stages 1 to 3
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}
variable [BaseHp]

private def halBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .notEqual (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 0))
      (.return (cw 1)) .skip)
    (.return (cw 0))

omit [BaseHp] in
private theorem code_hal :
    guestCode (nm "tx_has_access_list") = some ([(nm "tx", .one)], halBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_has_access_list =
      (nm "tx_has_access_list", [(nm "tx", .one)], halBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 315) (by decide)) ⟨_, rfl⟩ h

omit [BaseHp] in
theorem tx_has_access_list_val :
    FunSpec σ guestCtx (nm "tx_has_access_list")
      (fun vs s r _ => ∀ tx v, vs = [.val (.word tx)] → r = .returned (.val (.word v)) →
        rd s.memory (tx + BitVec.ofNat 64 0) ≠ 0 → v ≠ 0) := by
  intro vs body callee rs hl s hs hloc r hr tx v hvs hret hne
  subst hvs hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, hvs1, -, hA⟩ := lookupCode_one code_hal hl
  simp only [List.cons.injEq, and_true] at hvs1
  subst hvs1
  have htx : s.locals.lookup (nm "tx") = some (.val (.word tx)) := by rw [hloc]; exact hA
  let Q : Option (PanSemResultExact 64) → State σ → Prop := fun ro _ =>
    ro = some (.returned (.val (.word v))) → v ≠ 0
  have hH : Hoare σ guestCtx (fun t => t = s) halBody Q := by
    unfold halBody
    refine Spec.hoare_seq (R := fun ro t => ro = some (.returned (.val (.word (BitVec.ofNat 64 1))))) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_false' fun t ⟨ht, hc⟩ => ?_)
      · refine hoare_return fun _ _ _ rv hrv => ?_
        rw [ev_cw] at hrv; cases hrv; rfl
      · subst ht
        obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_false hc
        have htx' : ev t (.op .add [lv (nm "tx"), cw 0]) = some (.val (.word (tx + BitVec.ofNat 64 0))) :=
          ev_add2 (ev_lv_eq htx) (ev_cw t 0)
        obtain ⟨addr', ha', -, hmem⟩ := Spec.ev_load_one ha
        rw [htx'] at ha'
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha'
        subst ha'
        rw [ev_cw] at hb; cases hb
        simp only [ValueHOL.val.injEq] at hmem
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hcmp
        exact hne (by unfold MemSafe.rd; rw [← hmem]; simpa using hcmp)
    · intro ro t _ _ _ h hro
      rw [h] at hro
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hro
      rw [← hro]; decide
    · exact hoare_false' fun _ h => by cases h
  exact hH s hs rfl (by rw [hr]; trivial) (by rw [hr])

private theorem cw_dec_hal {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {k : ProgHOL 64} (hP : PtPre E) (hQT : ResIns (nm "hal") QT)
    (htx : En (nm "tx") = some (.val (.word E.tx)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hk : ∀ hv : BitVec 64, (rd E.s0.memory (E.tx + BitVec.ofNat 64 0) ≠ 0 → hv ≠ 0) →
      CW' (PA E (En.set (nm "hal") (.val (.word hv))) S) k (cbd k) QT) :
    CW' (PA E En S) (.decCall (nm "hal") .one (nm "tx_has_access_list") [lv (nm "tx")] k)
      (cbd (.decCall (nm "hal") .one (nm "tx_has_access_list") [lv (nm "tx")] k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => ∃ hv : BitVec 64, v = .val (.word hv) ∧
      (rd E.s0.memory (E.tx + BitVec.ofNat 64 0) ≠ 0 → hv ≠ 0) ∧ PB E S t)
    (Ek := fun v => En.set (nm "hal") v) (PreC := fun _ _ => True) hQT
    ?_ ?_ ?_ ?_ (hszW _ sz_one) (calleeCostP_tbl (List.all_eq_true.mp all_shards_isSome (nm "tx_has_access_list") (by decide))) (fun _ _ _ _ _ _ => trivial) ?_
  · intro k' Q' hQ' hk'
    refine hdecCallC2 hQ' tab_tx_has_access_list
      (callOK_any csOK_nil (by simp) rfl txhal_fin (fun s _ vs hvs => by rw [evs_length hvs]; rfl) hGl)
      tx_has_access_list_val
      (fun v f => ∃ hv : BitVec 64, v = .val (.word hv) ∧
        f = Fct.prop (rd E.s0.memory (E.tx + BitVec.ofNat 64 0) ≠ 0 → hv ≠ 0)) ?_ ?_
    · intro s vs callee v st D Γ Γ' p p' hpa hvs hr hL hstep hrun hc hR2 hsh f ⟨hv, hveq, hf⟩
      subst hveq hf
      have hev : evs s [lv (nm "tx")] = some [.val (.word E.tx)] :=
        evs_cons (ev_lv_eq (hpa.2 _ _ htx)) evs_nil
      rw [hev] at hvs; cases hvs
      obtain ⟨⟨D0, Γ0, p0, hr0, hD0, -⟩, -⟩ := hpa
      have htx0 := rd_tx hP hr0 hD0 (off := 0) (by norm_num) (by norm_num)
      intro hne
      exact hR2 E.tx hv rfl rfl (by change rd s.memory (E.tx + BitVec.ofNat 64 0) ≠ 0; rw [htx0]; exact hne)
    · intro v hsh
      obtain ⟨hv, rfl⟩ := val_of_shapeEq_one' hsh
      intro s hs hpa htr
      have himp : rd E.s0.memory (E.tx + BitVec.ofNat 64 0) ≠ 0 → hv ≠ 0 :=
        pa_prop hpa (Or.inr ⟨hv, rfl, rfl⟩)
      exact hk' (.val (.word hv)) hsh s hs
        ⟨⟨hv, rfl, himp, (pa_mono hpa (fun _ _ h => h) (fun f hf => Or.inl hf)).1⟩, hpa.2⟩ htr
  · intro v t l c ⟨hv, heq, himp, hb⟩; exact ⟨hv, heq, himp, pb_loc hb l c⟩
  · intro s st v hlk; exact lke_set (lke_restore hlk) _ v
  · intro v t w hl hlw ⟨hv, heq, himp, hb⟩
    have h1' := hl (nm "hal") v (env_set_self _ _ _)
    rw [h1'] at hlw; obtain rfl := Option.some.inj hlw
    exact ⟨hv, heq, himp, hb⟩
  · intro v hsh
    refine cw_pre_ex fun s _ ⟨⟨hv, hveq, himp, hb⟩, hl⟩ => ?_
    subst hveq
    exact ⟨PA E (En.set (nm "hal") (.val (.word hv))) S, ⟨hb, hl⟩, hk hv himp⟩

theorem cpt_c5a {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {ex0 : List (MlS × ValueHOL 64)} {fs rdl : List Fct} (hP : PtPre E) (hQT : LocIns QT)
    (C : CyB E En S rp rl buf n CV w ((nm "nal", .val (.word 0)) :: ex0) fs rdl) (hfr : nm "nal" ∉ ex0.map Prod.fst)
    (hk : ∀ nv : BitVec 64, NalOK E nv →
      (rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 → nv = cnt0 E) →
      CyB E (En.set (nm "nal") (.val (.word nv))) S rp rl buf n CV w ((nm "nal", .val (.word nv)) :: ex0) fs rdl →
      CW' (PA E (En.set (nm "nal") (.val (.word nv))) S) ptS49 (cbd ptS49) QT) :
    CW' (PA E En S) ptS47 (cbd ptS47) QT := by
  obtain ⟨C0, hex, hfx, hrd⟩ := C
  have hnal : En (nm "nal") = some (.val (.word 0)) := ex_get hex (List.mem_cons_self ..)
  have hex0 : EX En ex0 := fun p hp => hex p (List.mem_cons_of_mem _ hp)
  have hhal_none : En (nm "hal") = none := C0.un _ (by decide)
  unfold ptS47
  refine cw_dec_hal hP (locIns_resIns hQT _) C0.tx (fun g ty h => (C0.gl g ty h).1) fun hv himp => ?_
  have hnal' : (En.set (nm "hal") (.val (.word hv))) (nm "nal") = some (.val (.word 0)) := by
    rw [env_set_ne _ _ (by decide)]; exact hnal
  have htx' : (En.set (nm "hal") (.val (.word hv))) (nm "tx") = some (.val (.word E.tx)) := by
    rw [env_set_ne _ _ (by decide)]; exact C0.tx
  unfold ptS48
  refine cw_seqN (hc := Or.inl (by simp [ptS50, Wg.costFin, costA, cbd])) (P1 := fun t => ∃ nv,
      (NalOK E nv ∧ (rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 → nv = cnt0 E)) ∧
      PA E (En.set (nm "nal") (.val (.word nv))) S t) ?_ ?_
  · unfold ptS50
    refine hn_ite ?_ ?_
    · refine hn_post (hn_pre (hassignT (n := nm "nal") (w' := cnt0 E) ⟨_, hnal'⟩ ?_) (fun s _ h => h.1))
        (fun t _ h => ⟨cnt0 E, ⟨Or.inr rfl, fun _ => rfl⟩, ?_⟩)
      · intro s1 hpa1 v1 hv1
        obtain ⟨D, Γ, p, hr, hD, hL⟩ := hpa1.1
        have h1 := evI_ld (evI_add (evI_lv (hpa1.2 _ _ htx')) (evI_cw s1 216)) v1 hv1
        rw [h1, rd_tx hP hr hD (by norm_num) (by norm_num)]; rfl
      · refine pa_mono h (fun x vx hx => ?_) (fun _ hf => hf)
        by_cases hxn : x = nm "nal"
        · subst hxn
          rw [env_set_self] at hx ⊢; exact hx
        · rw [env_set_ne _ _ hxn] at hx ⊢
          have hxh : x ≠ nm "hal" := fun e => by subst e; rw [hhal_none] at hx; cases hx
          rw [env_set_ne _ _ hxh]; exact hx
    · refine hn_post (hn_pre hn_skip (fun s _ h => h)) (fun t _ ⟨h, hc⟩ => ⟨0, ⟨Or.inl rfl, fun h4 => ?_⟩, ?_⟩)
      · exfalso
        obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_false hc
        have hhv : t.locals.lookup (nm "hal") = some (.val (.word hv)) := h.2 _ _ (env_set_self _ _ _)
        rw [ev_lv_eq hhv] at ha; rw [ev_cw] at hb; cases ha; cases hb
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hcmp
        have hv0 : hv = 0 := by simpa using hcmp
        exact himp (by rw [h4]; decide) hv0
      · refine pa_mono h (fun x vx hx => ?_) (fun _ hf => hf)
        by_cases hxn : x = nm "nal"
        · subst hxn; rw [env_set_self] at hx; cases hx; exact hnal'
        · rw [env_set_ne _ _ hxn] at hx
          have hxh : x ≠ nm "hal" := fun e => by subst e; rw [hhal_none] at hx; cases hx
          rw [env_set_ne _ _ hxh]; exact hx
  · refine cw_exC fun nv ⟨hnv, hnv4⟩ => ?_
    exact hk nv hnv hnv4 ⟨cy_set C0 (x := nm "nal") (by decide) (by decide) _, ex_cons hex0 hfr _, hfx, hrd⟩

theorem cpt_c5b {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {ex0 : List (MlS × ValueHOL 64)} {fs : List Fct} {wt nv : BitVec 64}
    (hP : PtPreX E) (hQT : LocIns QT)
    (C : CyB E En S rp rl buf n CV w ((nm "nal", .val (.word nv)) :: ex0) fs (TeRd wt w))
    (hnv : NalOK E nv) (hfbt : Fct.fbuf wt 200 ∈ fs) (hppt : Fct.prop (BlkP wt 200) ∈ fs)
    (hfr1 : nm "al_addrs" ∉ ((nm "nal", (.val (.word nv) : ValueHOL 64)) :: ex0).map Prod.fst)
    (hfr2 : nm "nkeys" ∉ ((nm "nal", (.val (.word nv) : ValueHOL 64)) :: ex0).map Prod.fst)
    (hfr3 : nm "i" ∉ ((nm "nal", (.val (.word nv) : ValueHOL 64)) :: ex0).map Prod.fst)
    (hk : ∀ (En2 : Env) (S2 : FS) (wa : BitVec 64),
      CyB E En2 S2 rp rl buf n CV w
        ((nm "i", .val (.word 0)) :: (nm "nkeys", .val (.word 0)) :: (nm "al_addrs", .val (.word wa)) ::
          (nm "nal", .val (.word nv)) :: ex0)
        (Fct.arrbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat 1 20 ::
          Fct.arrbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat 0 20 ::
          Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20 ::
          Fct.prop (wt.toNat + 200 ≤ wa.toNat) :: Fct.prop (BlkP wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat) ::
          Fct.fbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat :: fs)
        (Fct.arrbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat 1 20 :: TeRd wt w) →
      CW' (PA E En2 S2) ptS54 (cbd ptS54) QT) :
    CW' (PA E En S) ptS49 (cbd ptS49) QT := by
  obtain ⟨C0, hex, hfx, hrd⟩ := C
  have hnal : En (nm "nal") = some (.val (.word nv)) := ex_get hex (List.mem_cons_self ..)
  have hbound := nalOK_lt hP.toPtPre hnv
  have hnn := nal_n hbound
  unfold ptS49
  refine cw_decAllocF2 (n := (nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8) (locIns_resIns hQT _)
    (fun s hpa => evI_mul (evI_add (evI_lv (hpa.2 _ _ hnal)) (evI_cw s 1)) (evI_cw s 8))
    (fun g ty h => (C0.gl g ty h).1) (by rw [hnn]; omega) [(wt, 200)] ?_ ?_
  · intro b hb
    simp only [List.mem_singleton] at hb
    subst hb
    exact ⟨fxs_get hfx hfbt, fxs_get hfx hppt, by norm_num, by norm_num⟩
  intro wa
  have C1 := cy_setF C0 (x := nm "al_addrs") (by decide) (by decide) (.val (.word wa))
    [Fct.fbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat,
      Fct.prop (BlkP wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat),
      Fct.prop (wt.toNat + 200 ≤ wa.toNat)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp)
  have hex1 := ex_cons hex (x := nm "al_addrs") hfr1 (.val (.word wa))
  have hfx1 := fxs_addF hfx [Fct.fbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat,
      Fct.prop (BlkP wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat),
      Fct.prop (wt.toNat + 200 ≤ wa.toNat)]
  have hrd1 := rdin_nr hrd (L := [Fct.fbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat,
      Fct.prop (BlkP wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat),
      Fct.prop (wt.toNat + 200 ≤ wa.toNat)]) (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp [Fct.reads])
  set nbl : Nat := ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat with hnbl
  have hwa_lookup : (En.set (nm "al_addrs") (.val (.word wa))) (nm "al_addrs") = some (.val (.word wa)) :=
    env_set_self _ _ _
  unfold ptS51
  refine cw_ghostF (Fct.arrbuf wa nbl 0 20)
    (fun s hpa D Γ p hr hL => arr0_holds hL (fxs_get hfx1 (by simp))) ?_
  refine cw_ghostF (Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20)
    (fun s hpa D Γ p hr hL => bufok0_pre hP.toPtPre hr hP.beCoin) ?_
  have hfx2 := fxs_addF (fxs_addF hfx1 [Fct.arrbuf wa nbl 0 20])
    [Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20]
  have hrd2 := rdin_nr (rdin_nr hrd1 (L := [Fct.arrbuf wa nbl 0 20]) (by simp [Fct.reads]))
    (L := [Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20]) (by simp [Fct.reads])
  have C2 := cy_addF (cy_addF C1 [Fct.arrbuf wa nbl 0 20] (by simp)) [Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20] (by simp)
  refine cw_seqN (hc := Or.inl (by simp [Wg.costFin, costA, cbd])) (hn_stArr (c := 0) (n := 20) (nblk := nbl) (xv := rd E.s0.memory (E.be + BitVec.ofNat 64 32))
    (fxs_get hfx2 (f := Fct.arrbuf wa nbl 0 20) (by simp)) (fxs_get hfx2 (f := Fct.fbuf wa nbl) (by simp))
    (fxs_get hfx2 (f := Fct.prop (BlkP wa nbl)) (by simp))
    (fxs_get hfx2 (f := Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20) (by simp))
    ?_ ?_ (by omega) hrd2 ?_) ?_
  · intro s hpa v hv
    have := evI_lv (hpa.2 _ _ hwa_lookup) v hv
    rw [this]; simp
  · intro s hpa v hv
    obtain ⟨D, Γ, p, hr, hD, hL⟩ := hpa.1
    have h1 := evI_ld (evI_add (evI_gv (be_lookup hP.toPtPre hr)) (evI_cw s 32)) v hv
    rw [h1, rd_be hP hr hD (by norm_num) (by norm_num)]
  · intro s hpa f hf y hy
    exact terd_ne_wa (S := addF (addF (addF S [Fct.fbuf wa nbl, Fct.prop (BlkP wa nbl), Fct.prop (wt.toNat + 200 ≤ wa.toNat)])
        [Fct.arrbuf wa nbl 0 20]) [Fct.bufok0 (rd E.s0.memory (E.be + BitVec.ofNat 64 32)) 20])
      (fxs_get hfx2 (f := Fct.prop (wt.toNat + 200 ≤ wa.toNat)) (by simp))
      (Or.inl (Or.inl (Or.inl (fxs_get hfx (f := Fct.prop (BlkP wt 200)) hppt))))
      (fxs_get hfx2 (f := Fct.prop (BlkP wa nbl)) (by simp)) s hpa f hf y hy 0 (by omega)
  have C3 := cy_addF C2 [Fct.arrbuf wa nbl 1 20] (by simp)
  have hfx3 := fxs_addF hfx2 [Fct.arrbuf wa nbl 1 20]
  have hrd3 := rdin_cons hrd2 (Fct.arrbuf wa nbl 1 20)
  unfold ptS52
  refine cw_decT (w := 0) (locIns_resIns hQT _) (fun s _ => evI_cw s 0) ?_
  unfold ptS53
  refine cw_decT (w := 0) (locIns_resIns hQT _) (fun s _ => evI_cw s 0) ?_
  have hfr2' : nm "nkeys" ∉ ((nm "al_addrs", (.val (.word wa) : ValueHOL 64)) :: (nm "nal", (.val (.word nv) : ValueHOL 64)) :: ex0).map Prod.fst := by
    intro hm; simp only [List.map_cons, List.mem_cons] at hm hfr2
    rcases hm with h | h
    · exact absurd h (by decide)
    · exact hfr2 h
  have hex2 := ex_cons hex1 (x := nm "nkeys") hfr2' (.val (.word 0))
  have hfr3' : nm "i" ∉ ((nm "nkeys", (.val (.word 0) : ValueHOL 64)) :: (nm "al_addrs", (.val (.word wa) : ValueHOL 64)) :: (nm "nal", (.val (.word nv) : ValueHOL 64)) :: ex0).map Prod.fst := by
    intro hm; simp only [List.map_cons, List.mem_cons] at hm hfr3
    rcases hm with h | h | h
    · exact absurd h (by decide)
    · exact absurd h (by decide)
    · exact hfr3 h
  have hex3 := ex_cons hex2 (x := nm "i") hfr3' (.val (.word 0))
  exact hk _ _ wa ⟨cy_set (cy_set C3 (x := nm "nkeys") (by decide) (by decide) _) (x := nm "i") (by decide) (by decide) _,
    hex3, fun f hf => hfx3 f (by simp at hf ⊢; tauto), hrd3⟩

end InitECandidate.Solver.MemSafe.PtC
