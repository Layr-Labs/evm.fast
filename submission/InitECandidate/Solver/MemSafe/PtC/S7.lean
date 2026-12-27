import InitECandidate.Solver.MemSafe.PtC.S6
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

theorem cpt_c8a {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv v1 v2 : BitVec 64} {nbl : Nat}
    (hQT : LocIns QT) (K : TeK E En S rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl)
    (hk : CW' (PA E En S) ptS67 (cbd ptS67) QT) : CW' (PA E En S) ptS60 (cbd ptS60) QT := by
  unfold ptS60
  refine cw_seqN (hn_stTeK K (off := 96) (k := 1) (hlen_lv_w K.hwa) (by norm_num) (by norm_num) (by norm_num)
    (Or.inl (by norm_num))) ?_
  unfold ptS62
  refine cw_seqN (hn_stTeK K (off := 104) (k := 1) (hlen_add1 K.hnal) (by norm_num) (by norm_num) (by norm_num)
    (Or.inl (by norm_num))) ?_
  unfold ptS63
  refine cw_seqN (hn_stTeK K (off := 112) (k := 1) (hlen_lv_w K.hak) (by norm_num) (by norm_num) (by norm_num)
    (Or.inl (by norm_num))) ?_
  unfold ptS64
  refine cw_seqN (hn_stTeK K (off := 120) (k := 1) (hlen_lv_w K.hnk) (by norm_num) (by norm_num) (by norm_num)
    (Or.inl (by norm_num))) ?_
  unfold ptS65
  refine cw_decAnyU (locIns_resIns hQT _) tab_tx_is_blob (by simp) rfl txisb_fin rfl
    (fun g ty h => (K.C0.gl g ty h).1) (K.C0.un _ (by decide)) ?_
  unfold ptS66
  refine cw_seqN (P1 := PA E En S) ?_ ?_
  · unfold ptS68
    refine hn_ite ?_ (hn_pre hn_skip (fun s _ h => h.1))
    refine hn_pre ?_ (fun s _ h => h.1)
    unfold ptS207
    refine hn_seq (hn_stTeK K (off := 128) (k := 1) (fun s hpa v hv => len_ld1 hv) (by norm_num) (by norm_num)
      (by norm_num) (Or.inl (by norm_num))) (hn_stTeK K (off := 136) (k := 1) (fun s hpa v hv => len_ld1 hv)
      (by norm_num) (by norm_num) (by norm_num) (Or.inl (by norm_num)))
  · exact hk

private theorem cw_dec_issc {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {k : ProgHOL 64} (hP : PtPre E) (hQT : ResIns (nm "issc") QT)
    (htx : En (nm "tx") = some (.val (.word E.tx)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hk : ∀ iv : BitVec 64, (iv ≠ 0 → rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4) →
      CW' (PA E (En.set (nm "issc") (.val (.word iv))) S) k (cbd k) QT) :
    CW' (PA E En S) (.decCall (nm "issc") .one (nm "tx_is_setcode") [lv (nm "tx")] k)
      (cbd (.decCall (nm "issc") .one (nm "tx_is_setcode") [lv (nm "tx")] k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => ∃ iv : BitVec 64, v = .val (.word iv) ∧
      (iv ≠ 0 → rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4) ∧ PB E S t)
    (Ek := fun v => En.set (nm "issc") v) (PreC := fun _ _ => True) hQT
    ?_ ?_ ?_ ?_ (hszW _ sz_one) (calleeCostP_tbl (List.all_eq_true.mp all_shards_isSome (nm "tx_is_setcode") (by decide))) (fun _ _ _ _ _ _ => trivial) ?_
  · intro k' Q' hQ' hk'
    refine hdecCallC2 hQ' tab_tx_is_setcode
      (callOK_any csOK_nil (by simp) rfl txissc_fin (fun s _ vs hvs => by rw [evs_length hvs]; rfl) hGl)
      M6.ValTxAuth.tx_is_setcode_val
      (fun v f => ∃ iv : BitVec 64, v = .val (.word iv) ∧
        f = Fct.prop (iv ≠ 0 → rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4)) ?_ ?_
    · intro s vs callee v st D Γ Γ' p p' hpa hvs hr hL hstep hrun hc hR2 hsh f ⟨iv, hveq, hf⟩
      subst hveq hf
      have hev : evs s [lv (nm "tx")] = some [.val (.word E.tx)] :=
        evs_cons (ev_lv_eq (hpa.2 _ _ htx)) evs_nil
      rw [hev] at hvs; cases hvs
      obtain ⟨⟨D0, Γ0, p0, hr0, hD0, -⟩, -⟩ := hpa
      have htx0 := rd_tx hP hr0 hD0 (off := 0) (by norm_num) (by norm_num)
      intro hne
      have h4 := hR2 E.tx iv rfl rfl hne
      change rd s.memory (E.tx + BitVec.ofNat 64 0) = _ at h4
      rw [htx0] at h4; exact h4
    · intro v hsh
      obtain ⟨iv, rfl⟩ := val_of_shapeEq_one' hsh
      intro s hs hpa htr
      have himp : iv ≠ 0 → rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 :=
        pa_prop hpa (Or.inr ⟨iv, rfl, rfl⟩)
      exact hk' (.val (.word iv)) hsh s hs
        ⟨⟨iv, rfl, himp, (pa_mono hpa (fun _ _ h => h) (fun f hf => Or.inl hf)).1⟩, hpa.2⟩ htr
  · intro v t l c ⟨iv, heq, himp, hb⟩; exact ⟨iv, heq, himp, pb_loc hb l c⟩
  · intro s st v hlk; exact lke_set (lke_restore hlk) _ v
  · intro v t w hl hlw ⟨iv, heq, himp, hb⟩
    have h1' := hl (nm "issc") v (env_set_self _ _ _)
    rw [h1'] at hlw; obtain rfl := Option.some.inj hlw
    exact ⟨iv, heq, himp, hb⟩
  · intro v hsh
    refine cw_pre_ex fun s _ ⟨⟨iv, hveq, himp, hb⟩, hl⟩ => ?_
    subst hveq
    exact ⟨PA E (En.set (nm "issc") (.val (.word iv))) S, ⟨hb, hl⟩, hk iv himp⟩

theorem cpt_c8b {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv : BitVec 64} {nbl : Nat}
    (hP : PtPreX E) (hQT : LocIns QT) (K : TeK E En S rp rl buf n CV w wt wa ak nv nkv 0 0 nbl)
    (hz1 : S (Fct.memw (wt + BitVec.ofNat 64 144) 0)) (hz2 : S (Fct.memw (wt + BitVec.ofNat 64 152) 0))
    (hk : ∀ v1 v2 : BitVec 64,
      (v1 = 0 ∧ v2 = 0 ∨ v1 = T1 E ∧ v2 = T2 E ∧ rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4) →
      TeK E En (Sx S wt v1 v2) rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl →
      CW' (PA E En (Sx S wt v1 v2)) ptS73 (cbd ptS73) QT) :
    CW' (PA E En S) ptS67 (cbd ptS67) QT := by
  have hissc_none : En (nm "issc") = none := K.C0.un _ (by decide)
  unfold ptS67
  refine cw_dec_issc hP.toPtPre (locIns_resIns hQT _) K.C0.tx (fun g ty h => (K.C0.gl g ty h).1) fun iv himp => ?_
  have hdrop : ∀ S' t, PA E (En.set (nm "issc") (.val (.word iv))) S' t → PA E En S' t := by
    intro S' t hpa'
    refine pa_mono hpa' (fun x vx hx => ?_) (fun _ hf => hf)
    have hxi : x ≠ nm "issc" := fun e => by subst e; rw [hissc_none] at hx; cases hx
    rw [env_set_ne _ _ hxi]; exact hx
  unfold ptS69
  refine cw_seqN (hc := Or.inl (by simp [ptS71, ptS206, Wg.costFin, costA, cbd])) (P1 := fun t => ∃ vv : BitVec 64 × BitVec 64,
      (vv.1 = 0 ∧ vv.2 = 0 ∨ vv.1 = T1 E ∧ vv.2 = T2 E ∧ rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4) ∧
      PA E En (Sx S wt vv.1 vv.2) t) ?_ ?_
  · unfold ptS71
    refine hn_ite ?_ ?_
    · intro s1 hs1 ⟨hpa1, hc1⟩ htr1
      obtain ⟨w1, hw1, hne1⟩ := hc1
      obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_true hw1 hne1
      have hiv : s1.locals.lookup (nm "issc") = some (.val (.word iv)) := hpa1.2 _ _ (env_set_self _ _ _)
      rw [ev_lv_eq hiv] at ha; rw [ev_cw] at hb; cases ha; cases hb
      have hiv_ne : iv ≠ 0 := by simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hcmp
      have h4 : rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 := himp hiv_ne
      have hres := pt_issc_then hP K s1 hs1 (hdrop S s1 hpa1) htr1
      exact ⟨hres.1, (T1 E, T2 E), Or.inr ⟨rfl, rfl, h4⟩, hres.2⟩
    · refine hn_post (hn_pre hn_skip (fun s1 _ h => hdrop S s1 h.1)) (fun t _ h => ⟨(0, 0), Or.inl ⟨rfl, rfl⟩, ?_⟩)
      refine pa_mono h (fun _ _ h => h) ?_
      intro f hf
      rcases hf with (hf | hf) | hf
      · exact hf.1
      · rw [List.mem_singleton] at hf; subst hf; exact hz1
      · rw [List.mem_singleton] at hf; subst hf; exact hz2
  · refine cw_exC fun vv hc => ?_
    have K' := tek_issc K vv.1 vv.2
    unfold ptS70
    refine cw_seqN (hn_stTeK K' (off := 160) (k := 1) (hlen_cw 1) (by norm_num) (by norm_num) (by norm_num)
      (Or.inr (by norm_num))) ?_
    unfold ptS72
    refine cw_seqN (hn_stTeK K' (off := 168) (k := 1) (hlen_lv_w K'.C0.idx) (by norm_num) (by norm_num) (by norm_num)
      (Or.inr (by norm_num))) ?_
    exact hk vv.1 vv.2 hc K'

theorem cpt_c8c {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv v1 v2 : BitVec 64} {nbl : Nat}
    (hQT : LocIns QT) (K : TeK E En S rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl)
    (hk : ∀ (En' : Env) (S' : FS) (th : BitVec 64), TeK E En' S' rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl →
      En' (nm "txh") = some (.val (.word th)) → S' (Fct.obj th tVAL 32) →
      CW' (PA E En' S') ptS79 (cbd ptS79) QT) :
    CW' (PA E En S) ptS73 (cbd ptS73) QT := by
  unfold ptS73
  refine cw_decAllocA (locIns_resIns hQT _) (e := cw 32) (n := BitVec.ofNat 64 32) (ty := tVAL)
    (fun s _ => evI_cw s 32) K.C0.gl plain_tVAL' tags_tVAL tval_reg tval_slot (by rw [tval_min]; norm_num)
    (by norm_num) (by norm_num) ?_
  intro th
  have hn32 : (BitVec.ofNat 64 32).toNat = 32 := rfl
  simp only [hn32]
  have K1 := tek_setF K (x := nm "txh") (by decide) (by unfold TeV; decide) (.val (.word th))
    [Fct.obj th tVAL 32, Fct.bufok0 th 32, Fct.prop (th.toNat % 8 = 0 ∧ heapBase ≤ th.toNat ∧ th.toNat + 32 ≤ heapEnd)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp [Fct.reads])
  have hth : (En.set (nm "txh") (.val (.word th))) (nm "txh") = some (.val (.word th)) := env_set_self _ _ _
  have hbf : addF S [Fct.obj th tVAL 32, Fct.bufok0 th 32,
      Fct.prop (th.toNat % 8 = 0 ∧ heapBase ≤ th.toNat ∧ th.toNat + 32 ≤ heapEnd)] (Fct.bufok0 th 32) := Or.inr (by simp)
  unfold ptS74
  refine cw_seqC ⟨Inv.costP_of_cost (by unfold callD cbd; exact cost_call (calleeCost_tbl (f := nm "keccak256")) (fun _ _ _ _ h => by simp at h)),
    hn_callC tab_keccak256 (callOK_keccak hth hbf (fun g ty h => (K1.C0.gl g ty h).1))⟩ ?_
  unfold ptS75
  refine cw_seqN (hn_stTeK K1 (off := 176) (k := 1) (hlen_lv_w hth) (by norm_num) (by norm_num) (by norm_num)
    (Or.inr (by norm_num))) ?_
  unfold ptS76
  refine cw_seqN (hn_stTeK K1 (off := 184) (k := 1) (hlen_rf 0 (by norm_num) K1.hint) (by norm_num) (by norm_num)
    (by norm_num) (Or.inr (by norm_num))) ?_
  unfold ptS77
  refine cw_seqN (hn_stTeK K1 (off := 192) (k := 1) (hlen_rf 1 (by norm_num) K1.hint) (by norm_num) (by norm_num)
    (by norm_num) (Or.inr (by norm_num))) ?_
  unfold ptS78
  refine cw_seqN hn_skip ?_
  exact hk _ _ th K1 hth (Or.inr (by simp))

end InitECandidate.Solver.MemSafe.PtC
