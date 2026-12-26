import InitECandidate.Solver.MemSafe.PtC.S10
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost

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
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}
variable [BaseHp]

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj}

theorem ctb1 {lw rp rl : BitVec 64} {QT : Option (PanSemResultExact 64) → State σ → Prop} (hP : TlPre K)
    (hQT : LocIns QT) (hL : LgOut K ref Z O lw)
    (hb32 : Z (K.E.bo + BitVec.ofNat 64 32) ∧ ref (K.E.bo + BitVec.ofNat 64 32) = K.E.rcs)
    (hk : ∀ (ref2 : BitVec 64 → BitVec 64) (Z2 : BitVec 64 → Prop) (nlw lpw : BitVec 64),
      (∀ a, Z a → Z2 a ∧ ref2 a = ref a) → (∀ a, Z2 a → Z a ∨ a = K.E.rcs + K.E.idx * 16 ∨ a = K.E.rcs + K.E.idx * 16 + 8) →
      (Z2 (K.E.rcs + K.E.idx * 16) ∧ ref2 (K.E.rcs + K.E.idx * 16) = rp) →
      (Z2 (K.E.rcs + K.E.idx * 16 + 8) ∧ ref2 (K.E.rcs + K.E.idx * 16 + 8) = rl) →
      nlw = ref (lw + 8) → lpw = ref lw →
      CW' (PAg (TL K.A ref2 Z2 O)
        ((((En3 K lw rp rl).set (nm "nl") (.val (.word nlw))).set (nm "lp") (.val (.word lpw))).set (nm "i") (.val (.word 0))))
        ptS155 (cbd ptS155) QT) :
    CW' (PAg (TL K.A ref Z O) (En3 K lw rp rl)) ptS148 (cbd ptS148) QT := by
  have hn1 := lgOut_nz hL (wt_c1 K)
  have hn2 := lgOut_nz hL (wt_c2 K)
  have hne12 : K.E.rcs + K.E.idx * 16 + 8 ≠ K.E.rcs + K.E.idx * 16 := bv_add8_ne _
  have hZne : ∀ a, Z a → a ≠ K.E.rcs + K.E.idx * 16 ∧ a ≠ K.E.rcs + K.E.idx * 16 + 8 :=
    fun a ha => ⟨fun e => hn1 (e ▸ ha), fun e => hn2 (e ▸ ha)⟩
  unfold ptS148
  refine cw_seqN (hn_st_rcs1 hP hb32 hn1 (en3_index K lw rp rl) (en3_rc K lw rp rl)) ?_
  unfold ptS149
  have hb32' : (Z (K.E.bo + BitVec.ofNat 64 32) ∨ K.E.bo + BitVec.ofNat 64 32 = K.E.rcs + K.E.idx * 16) ∧
      (fun a => if a = K.E.rcs + K.E.idx * 16 then rp else ref a) (K.E.bo + BitVec.ofNat 64 32) = K.E.rcs := by
    refine ⟨Or.inl hb32.1, ?_⟩
    simp only [if_neg (hZne _ hb32.1).1]
    exact hb32.2
  refine cw_seqN (hn_st_rcs2 hP hb32' ?_ (en3_index K lw rp rl) (en3_rc K lw rp rl)) ?_
  · rintro (h | h)
    · exact hn2 h
    · exact hne12 h
  have hB := bloc_tl K.A (fun a => if a = K.E.rcs + K.E.idx * 16 + 8 then rl else
    (fun a => if a = K.E.rcs + K.E.idx * 16 then rp else ref a) a)
    (fun a => (Z a ∨ a = K.E.rcs + K.E.idx * 16) ∨ a = K.E.rcs + K.E.idx * 16 + 8) (O := O)
  unfold ptS151
  refine cw_decT_g hB (locIns_resIns hQT _) (w := ref (lw + 8)) ?_ ?_
  · intro s hpa v hv
    obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
    have h1 := evI_ld (evI_add (evI_lv (hlk _ _ (en3_logs K lw rp rl))) (evI_cw s 8))
    have h2 := h1 v hv
    have hk8 := hL.rd8 _ _ s Γ p hr (fun a ha => ⟨Or.inl (Or.inl ha), by
      simp only [if_neg (hZne a ha).2, if_neg (hZne a ha).1]⟩)
    show v = .val (.word (ref (lw + 8)))
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (lw + 8))) = _
    rw [hk8]
  unfold ptS153
  refine cw_decT_g hB (locIns_resIns hQT _) (w := ref lw) ?_ ?_
  · intro s hpa v hv
    obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
    have hlg' : ((En3 K lw rp rl).set (nm "nl") (.val (.word (ref (lw + 8))))) (nm "logs") = some (.val (.word lw)) := by
      rw [env_set_ne _ _ (by decide)]; exact en3_logs K lw rp rl
    have h1 := evI_ld (evI_add (evI_lv (hlk _ _ hlg')) (evI_cw s 0))
    have h2 := h1 v hv
    have hk0 := hL.rd0 _ _ s Γ p hr (fun a ha => ⟨Or.inl (Or.inl ha), by
      simp only [if_neg (hZne a ha).2, if_neg (hZne a ha).1]⟩)
    show v = .val (.word (ref lw))
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (lw + BitVec.ofNat 64 0))) = _
    simpa using hk0
  unfold ptS154
  refine cw_seqN (hassignT_g hB (w' := 0) (fun s _ v hv => (evI_cw s 0) v hv)) ?_
  refine hk _ _ (ref (lw + 8)) (ref lw) (fun a ha => ⟨Or.inl (Or.inl ha), ?_⟩) ?_ ⟨Or.inl (Or.inr rfl), ?_⟩ ⟨Or.inr rfl, ?_⟩ rfl rfl
  · simp only [if_neg (hZne a ha).2, if_neg (hZne a ha).1]
  · intro a ha
    rcases ha with (ha | ha) | ha
    · exact Or.inl ha
    · exact Or.inr (Or.inl ha)
    · exact Or.inr (Or.inr ha)
  · simp only [if_neg hne12.symm, if_true]
  · simp only [if_true]

end

theorem ctb2 {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
    {LLv lpw nlw : BitVec 64} {QT : Option (PanSemResultExact 64) → State σ → Prop} (hP : TlPre K)
    (hz : Z (K.E.bo + BitVec.ofNat 64 40) ∧ ref (K.E.bo + BitVec.ofNat 64 40) = LLv)
    (hLL : ∃ o ∈ K.E.Γ0, o.base = LLv ∧ o.ty = tLSTh)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hZlog : ∀ o ∈ K.E.Γ0, o.ty = tLOG → ∀ k, o.HasSlot k → Z (o.cell k) ∧ ref (o.cell k) = K.ref0 (o.cell k))
    (hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z a ∧ ref a = K.ref0 a)
    (hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))))
    (hnl : En (nm "nl") = some (.val (.word nlw))) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hlp : En (nm "lp") = some (.val (.word lpw)))
    (hslot : En (nm "slot") = none) (hi : En (nm "i") = none)
    (hk : CW' (PAg (TLB K ref Z O) En) ptS156 (cbd ptS156) QT) :
    CW' (PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word 0)))) ptS155 (cbd ptS155) QT := by
  have hB := bloc_tlB K ref Z (O := O)
  unfold ptS155
  refine cw_seqC (P1 := PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word (BitVec.ofNat 64 nlw.toNat))))) ?_
    (cw_pre hk fun s _ h => pag_mono h (env_mono_set hi _) (fun _ h => h))
  have hnl' : ∀ x : BitVec 64, (En.set (nm "i") (.val (.word x))) (nm "nl") = some (.val (.word nlw)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hnl
  have h25 : (2 : Nat) ^ 25 < 2 ^ 63 := by norm_num
  have h58 : (2 : Nat) ^ 25 < 2 ^ 58 := by norm_num
  refine ⟨?_, ?_⟩
  · rw [cbdLogPush]
    unfold ptS157 logPushLoopPriceG
    let P (x : BitVec 64) := PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word x)))
    let I (s : State σ) := ∃ x : BitVec 64, x.toNat ≤ nlw.toNat ∧ P x s
    let μ (s : State σ) := match s.locals.lookup (nm "i") with
      | some (.val (.word x)) => nlw.toNat - x.toNat
      | _ => 0
    have hguard : ∀ (x : BitVec 64) (s : State σ), x.toNat ≤ nlw.toNat → P x s →
        CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "nl"))) → x.toNat < nlw.toNat := fun x s hx hp hc =>
      cond_lt_gen (evI_lv (hp.2 _ _ (env_set_self _ _ _))) (evI_lv (hp.2 _ _ (hnl' x))) (by omega) (by omega) hc
    have hbody_cost : ∀ (x : BitVec 64), Inv.CostP σ guestCtx (P x) ptS184 (1 + InitECandidate.Solver.Tight2.bLpFast + 0) := by
      intro x
      unfold ptS184 ptS185
      refine Band.costP_decCall (InitECandidate.Solver.Tight2.lst_push_cost_G (σ := σ)) ?_
        (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_assign _ _ _)))
      intro s _ hpa vs hvs callee
      obtain ⟨⟨Γ, p, hr, -⟩, _⟩ := hpa
      obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
      have h40s : rd s.memory (K.E.bo + BitVec.ofNat 64 40) = LLv := by
        rw [hr.keep _ hz.1, hz.2]
      have hx1' : x1 = .val (.word LLv) := by
        have h := evI_ld (evI_add (evI_gv (tl_glob_bo hr hP.B.hbo)) (evI_cw s 40))
        have h2 := h x1 hx1
        rw [h2]; show ValueHOL.val (HolWordLab.word (rd s.memory (K.E.bo + BitVec.ofNat 64 40))) = _
        rw [h40s]
      have hx2' : x2 = .val (.word (BitVec.ofNat 64 8)) := (evI_cw s 8) x2 hx2
      subst hx1' hx2'
      obtain ⟨o0, ho0, hob0, hot0⟩ := hLL
      obtain ⟨L, hL, hLb, hLt, -⟩ := hr.ext o0 ho0
      have hLbase : L.base = LLv := hLb.trans hob0
      have hLty : L.ty = tLSTh := hLt.trans hot0
      refine ⟨Γ, L, (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG, hL, by rw [hLty]; decide, ?_⟩
      rw [hLbase, hLty]; rfl
    refine Inv.CostP.pre (P := I)
      (AcceptedExactWhileCost.costP_while_exact (I := I) μ (2 ^ 25)
        (fun s ⟨x, hx, hp⟩ => ⟨x, hx, pag_decClock hB hp⟩)
        (fun _ => rfl)
        (fun s hs ⟨⟨x, _, hp⟩, _⟩ hg => hbody_cost x s hs hp hg)
        ?_ ?_ ?_ ?_)
      (fun s _ hp => ⟨0, Nat.zero_le _, hp⟩)
    · intro s hs ⟨⟨x, hx, hp⟩, hc⟩ ht _
      have hlt := hguard x s hx hp hc
      obtain ⟨_, hp'⟩ := hn_body1 hP hz hLL hBC hZlog hZaf hEl hnlb hslot hlp x hlt s hs hp ht
      exact ⟨x + BitVec.ofNat 64 1, by rw [bv_succ (by omega)]; omega, hp'⟩
    · intro s _ ⟨x, _, hp⟩ _
      have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hp.2 _ _ (env_set_self _ _ _)
      simp [μ, hi]; omega
    · intro s _ ⟨x, hx, hp⟩ hc
      have hlt := hguard x s hx hp hc
      have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hp.2 _ _ (env_set_self _ _ _)
      simp [μ, hi]; omega
    · intro k s hs ⟨⟨x, hx, hp⟩, hc, hk⟩ ht _
      have hlt := hguard x s hx hp hc
      obtain ⟨_, hp'⟩ := hn_body1 hP hz hLL hBC hZlog hZaf hEl hnlb hslot hlp x hlt s hs hp ht
      have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hp.2 _ _ (env_set_self _ _ _)
      have hi' : (evaluateHOLFiniteState s ptS184).2.locals.lookup (nm "i") = some (.val (.word (x + BitVec.ofNat 64 1))) :=
        hp'.2 _ _ (env_set_self _ _ _)
      have hsucc : (x + BitVec.ofNat 64 1).toNat = x.toNat + 1 := bv_succ (by omega)
      have hk' : nlw.toNat - x.toNat = k := by simpa [μ, hi] using hk
      have hμ' : μ (evaluateHOLFiniteState s ptS184).2 = nlw.toNat - (x.toNat + 1) := by simp only [μ, hi', hsucc]
      rw [hμ']; omega
  · unfold ptS157
    refine hn_cloopG (B := TLB K ref Z O) (En := En) (i := nm "i") (N := nlw.toNat) hB ?_ ?_ (by omega) ?_
    · intro x s hx hpa hc
      exact cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
    · intro x s hx hpa hc
      exact cond_lt_gen_false (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
    · intro x hx
      exact hn_body1 hP hz hLL hBC hZlog hZaf hEl hnlb hslot hlp x hx

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem ctb3a {nlw : BitVec 64} (hQT : LocIns QT) (hnl : En (nm "nl") = some (.val (.word nlw)))
    (hcap : En (nm "stable_log_cap") = none)
    (hk : CW' (PAg (TLB K ref Z O) (En.set (nm "stable_log_cap") (.val (.word (capOf nlw))))) ptS159 (cbd ptS159) QT) :
    CW' (PAg (TLB K ref Z O) En) ptS156 (cbd ptS156) QT := by
  have hB := bloc_tlB K ref Z (O := O)
  unfold ptS156
  refine cw_decT_g hB (locIns_resIns hQT _) (w := nlw) (fun s hpa v hv => (evI_lv (hpa.2 _ _ hnl)) v hv) ?_
  unfold ptS158
  have hcap' : (En.set (nm "stable_log_cap") (.val (.word nlw))) (nm "stable_log_cap") = some (.val (.word nlw)) :=
    env_set_self _ _ _
  refine cw_seqN (P1 := PAg (TLB K ref Z O) (En.set (nm "stable_log_cap") (.val (.word (capOf nlw))))) ?_ hk
  unfold ptS160
  refine hn_ite ?_ ?_
  · refine hoare_assign fun s hs ⟨hpa, w, hw, hw0⟩ v hv _ => ⟨rfl, ?_⟩
    have hA : EvI s (lv (nm "stable_log_cap")) (.val (.word nlw)) := evI_lv (hpa.2 _ _ hcap')
    have hnl0 : nlw = 0 := cond_eq_gen hA (evI_cw s 0) ⟨w, hw, hw0⟩
    have hv1 := (evI_cw s 1) v hv
    subst hv1
    have hcapw : capOf nlw = 1 := by unfold capOf; rw [if_pos hnl0]
    rw [hcapw]
    have := pag_set hB hpa (nm "stable_log_cap") (.val (.word (BitVec.ofNat 64 1)))
    exact pag_mono this (fun y v h => by rw [env_set_set_same]; exact h) (fun s h => h)
  · refine hoare_skip fun s hs ⟨hpa, hc⟩ => ⟨rfl, ?_⟩
    have hA : EvI s (lv (nm "stable_log_cap")) (.val (.word nlw)) := evI_lv (hpa.2 _ _ hcap')
    have hne : nlw ≠ 0 := cond_eq_gen_false hA (evI_cw s 0) hc
    have hcapw : capOf nlw = nlw := by unfold capOf; rw [if_neg hne]
    rw [hcapw]
    exact hpa

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem ctb3b {nlw : BitVec 64} (hP : TlPre K) (hQT : LocIns QT)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hnl : En (nm "nl") = some (.val (.word nlw))) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hcap : En (nm "stable_log_cap") = some (.val (.word (capOf nlw))))
    (hsl : En (nm "stable_logs") = none) (hlp : En (nm "stable_lp") = none) (hi : En (nm "i") = none)
    (hk : ∀ l q : BitVec 64,
      CW' (PAg (fun u => ∃ Γ p,
          TlS K.A ref Z (O ++ [⟨q, tLSTAh, 8 * (capOf nlw).toNat⟩] ++ [⟨l, tLSTh, 24⟩]) u Γ p ∧
          BoLogsImp K Γ u p ∧
          (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (((En.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q))).set (nm "i")
          (.val (.word 0)))) ptS164 (cbd ptS164) QT) :
    CW' (PAg (TLB K ref Z O) En) ptS159 (cbd ptS159) QT := by
  have hc0 : 0 < (capOf nlw).toNat := capOf_pos
  have hc25 : (capOf nlw).toNat ≤ 2 ^ 25 := capOf_le hnlb
  have hEC : 8 * (capOf nlw).toNat < 2 ^ 64 := by
    have : (2 : Nat) ^ 25 < 2 ^ 60 := by norm_num
    have : (2 : Nat) ^ 60 * 8 ≤ 2 ^ 64 := by norm_num
    omega
  have hf := sumSpec_lstNewV (σ := σ) (t := tLSTh) (c := (capOf nlw).toNat) lstTLSTh_ok (by decide) hc0
    (by rw [lstE_tLSTh]; exact hEC)
  have hcn : (BitVec.ofNat 64 (capOf nlw).toNat) = capOf nlw := by simp
  unfold ptS159
  refine cw_decCallKT (locIns_resIns hQT _)
    ((sumSpecA_relX hf).and (funSpec_pt_gw_all guestCtx_code lstnew_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have hx1' : x1 = .val (.word (BitVec.ofNat 64 (lstE tLSTh))) := by
    rw [lstE_tLSTh]; exact (evI_cw s 8) x1 hx1
  have hx2' : x2 = .val (.word (BitVec.ofNat 64 (capOf nlw).toNat)) := by
    rw [hcn]; exact (evI_lv (hlk _ _ hcap)) x2 hx2
  subst hx1' hx2'
  obtain ⟨Γ', p', l, q, hc, hrun, hv, hΓ, hm0, hm8, hm16⟩ := lstnew_core hc0 hEC hr (callee := callee) (v := v) hR hgl
  subst hv
  set c := (capOf nlw).toNat with hcdef
  have harr_l : (⟨q, tLSTAh, lstE tLSTh * c⟩ : Obj) ∈ Γ' := by rw [hΓ]; simp
  have harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ Γ' := by rw [lstE_tLSTh] at harr_l; exact harr_l
  have hdhr : (⟨l, tLSTh, 24⟩ : Obj) ∈ Γ' := by rw [hΓ]; simp
  have hLay' := tl_layout hrun
  have hne_prev : ∀ o ∈ Γ, l ≠ o.base ∧ q ≠ o.base := by
    intro o ho
    let Γ1 : Gam := Γ ++ [⟨q, tLSTAh, lstE tLSTh * c⟩] ++ [⟨l, tLSTh, 24⟩]
    have hLay'' : Layout guestC p' Γ1 := by dsimp only [Γ1]; rwa [← hΓ]
    obtain ⟨i, hi, rfl⟩ := List.getElem_of_mem ho
    have hi1 : i < Γ1.length := by simp [Γ1]; omega
    have hjq : Γ.length < Γ1.length := by simp [Γ1]
    have hjl : Γ.length + 1 < Γ1.length := by simp [Γ1]
    have hget_i : Γ1[i]'hi1 = Γ[i]'hi := by simp [Γ1, List.getElem_append_left hi]
    have hget_q : Γ1[Γ.length]'hjq = ⟨q, tLSTAh, lstE tLSTh * c⟩ := by simp [Γ1]
    have hget_l : Γ1[Γ.length + 1]'hjl = ⟨l, tLSTh, 24⟩ := by simp [Γ1]
    have hpos_i : 0 < (Γ[i]'hi).size := (hLay''.1 _ (hget_i ▸ List.getElem_mem hi1)).2.2.1
    have hpos_q : 0 < lstE tLSTh * c := (hLay''.1 _ (hget_q ▸ List.getElem_mem hjq)).2.2.1
    have hpos_l : 0 < (24 : Nat) := by omega
    constructor
    · intro heq
      have hdis := hLay''.2 i (Γ.length + 1) hi1 hjl (by omega)
      rw [hget_i, hget_l] at hdis; simp only [Obj.hi, Obj.lo] at hdis; rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
    · intro heq
      have hdis := hLay''.2 i Γ.length hi1 hjq (by omega)
      rw [hget_i, hget_q] at hdis; simp only [Obj.hi, Obj.lo] at hdis; rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
  have hnoAC : ∀ a, ArgCells (HtabEntries.lnSigL tLSTh c).params
      [.val (.word (BitVec.ofNat 64 (lstE tLSTh))), .val (.word (BitVec.ofNat 64 c))] a →
      ¬ ProtCell guestC Γ a := by
    rintro a ⟨i, w, -, ⟨n, hn, -⟩ | ⟨j, c', d, x, hn, -, -⟩⟩ <;>
      (have := List.mem_of_getElem? hn; simp [HtabEntries.lnSigL] at this)
  have hbl_st : BoLogsImp K Γ' st p' := by
    intro hBL0
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    exact boLogs_of_sumCore hGe hc hnoAC (hbl hBL0) (fun _ _ h => h.2.elim)
  have hbl_ne : BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo →
      l ≠ K.E.bo ∧ l ≠ rd st.memory (K.E.bo + BitVec.ofNat 64 40) ∧
      l ≠ rd st.memory (K.E.bo + BitVec.ofNat 64 72) ∧
      l ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) ∧
      q ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
    intro hBL0
    have hBLs := hbl hBL0
    obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, -, -, -⟩ := hBLs
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    have hLay0 := tl_layout hr
    have keep0 : ∀ o ∈ Γ, (o.ty = tBO ∨ o.ty = tLSTh) → ∀ j, o.HasSlot j →
        rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
      intro o ho hty j hj
      have hpr : (guestC.ty o.ty).slot j = .prot := by
        rcases hty with h | h
        · rw [h]; exact slot_block (by simp [blockTys]) j
        · rw [h]; exact lst_prot tLSTh (by decide) j
      have hm := sumCore_protW (PW := fun _ => False) hc hGe hnoAC
        (fun _ _ h => h.2.elim) (o.cell j) ⟨o, ho, j, hj, hpr, rfl⟩ id
      unfold rd; rw [hm]; rfl
    have hobSz : 88 ≤ ob.size := by have := (hLay0.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
    have hlgSz : 24 ≤ lg.size := lst_size (gamOK_of_layout hLay0) hlg (by rw [hlgt]; decide)
    have h40 : rd st.memory (K.E.bo + BitVec.ofNat 64 40) = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by
      have := keep0 ob hob (Or.inl hobt) 5 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; rwa [hobb] at this
    have h72 : rd st.memory (K.E.bo + BitVec.ofNat 64 72) = rd s.memory (K.E.bo + BitVec.ofNat 64 72) := by
      have := keep0 ob hob (Or.inl hobt) 9 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; rwa [hobb] at this
    have hlg0 : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) =
        rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      have := keep0 lg hlg (Or.inr hlgt) 0 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; simpa [hlgb] using this
    obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
    obtain ⟨-, -, -, -, -, xlg, hxlg, hxlgb, -, -⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
    have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      unfold lP Obj.cell; rw [hlgb]; simp
    rw [h40, h72, hlg0]
    exact ⟨(hobb ▸ (hne_prev ob hob).1), (hlgb ▸ (hne_prev lg hlg).1), (hrlb ▸ (hne_prev rl hrl).1),
      (hlgP ▸ hxlgb ▸ (hne_prev xlg hxlg).1), (hlgP ▸ hxlgb ▸ (hne_prev xlg hxlg).2)⟩
  have hrA := tl_addO hrun harr (show (guestC.ty tLSTAh).region = Region.heap by decide)
  have hr1 := tl_addO hrA hdhr (show (guestC.ty tLSTh).region = Region.heap by decide)
  have hr1' := tl_set hr1 (nm "stable_logs") (.val (.word l))
  have hlk1 : LKE (En.set (nm "stable_logs") (.val (.word l)))
      (setVarHOLFinite (nm "stable_logs") (.val (.word l)) { st with locals := s.locals }) :=
    lke_set (lke_restore hlk) _ _
  have hk0 : (⟨l, tLSTh, 24⟩ : Obj).HasSlot 0 := by simp [Obj.HasSlot]
  have hk1 : (⟨l, tLSTh, 24⟩ : Obj).HasSlot 1 := by simp [Obj.HasSlot]
  have hreg : (guestC.ty tLSTh).region = Region.heap := by decide
  have hst : guestSt tLSTh = false := by decide
  have hBCΓ := bc_ext hr1 hrun.ext hBC
  have hZl : ¬ Z l := by
    have := z_ne_cell hr1 hBCΓ hdhr (x := ⟨l, tLSTh, 24⟩) (lst_not_bk lstTLSTh_ok) hk0
    simpa [Obj.cell] using this
  have hZl8 : ¬ Z (l + BitVec.ofNat 64 8) := by
    have := z_ne_cell hr1 hBCΓ hdhr (x := ⟨l, tLSTh, 24⟩) (lst_not_bk lstTLSTh_ok) hk1
    simpa [Obj.cell] using this
  have hcn' : (BitVec.ofNat 64 c).toNat = c := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  have hG' : G guestC (HR σ) Γ' { st with memory := Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw } :=
    G_st_newhdr hrun.hG hdhr harr_l hm0 hm16 hcn' (by have := capOf_ge (nlw := nlw); omega) hc0
  have hnlk : (En.set (nm "stable_logs") (.val (.word l))) (nm "nl") = some (.val (.word nlw)) := by
    rw [env_set_ne _ _ (by decide)]; exact hnl
  have hlk_sl : (setVarHOLFinite (nm "stable_logs") (.val (.word l)) { st with locals := s.locals }).locals.lookup
      (nm "stable_logs") = some (.val (.word l)) := lk_set_self _ _ _
  have hl0 : l + BitVec.ofNat 64 0 = l := by simp
  have hne8 : l ≠ l + BitVec.ofNat 64 8 := by
    intro he
    have := congrArg BitVec.toNat he
    have h8 : (BitVec.ofNat 64 8).toNat = 8 := rfl
    rw [BitVec.toNat_add, h8] at this
    have hb := (tl_ord hr1').2.1
    have hl := (tl_layout hr1').1 _ hdhr
    have hlive' := hl.2.2.2.2
    rw [show (guestC.ty (⟨l, tLSTh, 24⟩ : Obj).ty).region = Region.heap from hreg] at hlive'
    have : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
    obtain ⟨hh1, hh2⟩ := hlive'
    simp only [Obj.lo] at hh2
    omega
  let B1 : State σ → Prop := fun u => ∃ Γ1 p1,
    TlS K.A (fun a => if a = l then q else ref a) (fun a => Z a ∨ a = l)
      (O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩]) u Γ1 p1 ∧
    BoLogsImp K Γ1 u p1 ∧
    (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40)))
  have hB1 : BLoc B1 := fun u' loc' clk' ⟨Γ1, p1, hr1'', hbl1, hqne⟩ =>
    ⟨Γ1, p1, tl_loc hr1'' loc' clk', hbl1, hqne⟩
  unfold ptS161
  refine cw_seqN (P1 := PAg B1 (En.set (nm "stable_logs") (.val (.word l)))) ?_ ?_
  · refine hoare_store fun s' hs' h1 w' v' mem hw' hv' hmem => ?_
    subst h1
    have hw'' := (evI_add (evI_lv hlk_sl) (evI_cw _ 8)) _ hw'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw''
    subst hw''
    have hv'' := (evI_lv (hlk1 _ _ hnlk)) _ hv'
    subst hv''
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    refine ⟨rfl, ?_⟩
    have h2 := tl_store_gen hr1' hZl8 (by simpa [Obj.cell] using cell_in (tl_ord hr1') (tl_layout hr1') hdhr (o := ⟨l, tLSTh, 24⟩) hk1) hG'
    have h3 := tl_extend h2 (c := l) (x := q)
      ⟨⟨l, tLSTh, 24⟩, hdhr, hreg, hst, 0, hk0, lstH_prot 0, by unfold Obj.cell; simp⟩
      (by
        show rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) l = q
        rw [rd_upd_ne _ _ hne8]
        simpa [hl0] using hm0)
    refine ⟨⟨Γ', p', h3, ?_, ?_⟩, hlk1⟩
    · intro hBL0
      obtain ⟨h1, h2', h3', h4', -⟩ := hbl_ne hBL0
      have hc1 : (⟨l, tLSTh, 24⟩ : Obj).cell 1 = l + BitVec.ofNat 64 8 := rfl
      rw [← hc1]
      exact boLogs_upd_obj hrun.hG hrun.hp (hbl_st hBL0) hdhr hk1 h1 h2' h3' h4' (by show tLSTh ≠ tLOG; decide) nlw
    · intro hBL0
      obtain ⟨h1, h2', -, -, hqne⟩ := hbl_ne hBL0
      obtain ⟨⟨ob', hob', hobb', hobt'⟩, ⟨lg', hlg', hlgb', hlgt'⟩, -⟩ := hbl_st hBL0
      have hobSz' : 88 ≤ ob'.size := by have := (hLay'.1 ob' hob').2.2.2.1; rw [hobt'] at this; exact this
      have hlgSz' : 24 ≤ lg'.size := lst_size (gamOK_of_layout hLay') hlg' (by rw [hlgt']; decide)
      have h40' : rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (K.E.bo + BitVec.ofNat 64 40) =
          rd st.memory (K.E.bo + BitVec.ofNat 64 40) := by
        have hco : ob'.cell 5 = K.E.bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb']
        rw [← hco, rd_upd_ne _ _ (fun he => h1 (by
          have hc1 : l + BitVec.ofNat 64 8 = (⟨l, tLSTh, 24⟩ : Obj).cell 1 := rfl
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hrun) hLay' hob' hdhr (by unfold Obj.HasSlot; omega) hk1 (he.trans hc1)
          exact hobb'))]
      have hlg0' : rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) =
          rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        have hcl : lg'.cell 0 = rd st.memory (K.E.bo + BitVec.ofNat 64 40) := by unfold Obj.cell; rw [hlgb']; simp
        rw [← hcl, rd_upd_ne _ _ (fun he => h2' (by
          have hc1 : l + BitVec.ofNat 64 8 = (⟨l, tLSTh, 24⟩ : Obj).cell 1 := rfl
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hrun) hLay' hlg' hdhr (by unfold Obj.HasSlot; omega) hk1 (he.trans hc1)
          exact hlgb'))]
      show q ≠ rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw)
        (rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (K.E.bo + BitVec.ofNat 64 40))
      rw [h40', hlg0']; exact hqne
  · unfold ptS162
    refine cw_decT_g hB1 (locIns_resIns hQT _) (w := q) ?_ ?_
    · intro s'' hpa v'' hv''
      obtain ⟨⟨Γ1, p1, hr1'', -, -⟩, hlk''⟩ := hpa
      have hsl'' : s''.locals.lookup (nm "stable_logs") = some (.val (.word l)) := hlk'' _ _ (env_set_self _ _ _)
      have h := evI_ld (evI_add (evI_lv hsl'') (evI_cw s'' 0))
      have h2 := h v'' hv''
      have hkl := hr1''.keep (l + BitVec.ofNat 64 0) (by rw [hl0]; exact Or.inr rfl)
      rw [h2]
      show ValueHOL.val (HolWordLab.word (rd s''.memory (l + BitVec.ofNat 64 0))) = _
      rw [hkl]
      simp [hl0]
    · unfold ptS163
      refine cw_seqN (hassignT_g hB1 (w' := 0) (fun s hpa v hv => (evI_cw s 0) v hv)) ?_
      refine cw_pre (hk l q) ?_
      intro t _ ⟨⟨Γ1, p1, ht, hbl1, hqne⟩, hlk'⟩
      refine ⟨⟨Γ1, p1, tl_ref_congr (tl_restrict ht (fun a ha => Or.inl ha)) (fun a ha => by
        have hne : a ≠ l := fun he => hZl (he ▸ ha)
        show ref a = if a = l then q else ref a
        rw [if_neg hne]), hbl1, hqne⟩, hlk'⟩

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

theorem ctb4 {q nlw : BitVec 64} {c : Nat} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ O) (hcl : nlw.toNat ≤ c) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hsp : En (nm "stable_lp") = some (.val (.word q))) (hnl : En (nm "nl") = some (.val (.word nlw)))
    (hk : CW' (PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word (BitVec.ofNat 64 nlw.toNat))))) ptS165 (cbd ptS165) QT) :
    CW' (PAg (fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
        (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (En.set (nm "i") (.val (.word 0)))) ptS164 (cbd ptS164) QT := by
  let Bq : State σ → Prop := fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
    (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40)))
  have hB : BLoc Bq := fun s l clk ⟨Γ, p, hr, hbl, hq⟩ => ⟨Γ, p, tl_loc hr l clk, hbl, hq⟩
  unfold ptS164
  have hnl' : ∀ x : BitVec 64, (En.set (nm "i") (.val (.word x))) (nm "nl") = some (.val (.word nlw)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hnl
  have h25 : (2 : Nat) ^ 25 < 2 ^ 63 := by norm_num
  have h58 : (2 : Nat) ^ 25 < 2 ^ 58 := by norm_num
  refine cw_seqC (P1 := PAg Bq (En.set (nm "i") (.val (.word (BitVec.ofNat 64 nlw.toNat))))) ⟨?_, ?_⟩
    (cw_pre hk fun s _ ⟨⟨Γ, p, hr, hbl, _⟩, hlk⟩ => ⟨⟨Γ, p, hr, hbl⟩, hlk⟩)
  · rw [cbdLogCopyLoop]; unfold ptS166 logCopyLoopPrice
    let I : State σ → Prop := fun s =>
      s.locals.lookup (nm "nl") = some (.val (.word nlw)) ∧
      ∃ x : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word x)) ∧ x.toNat ≤ nlw.toNat
    let μ : State σ → Nat := fun s =>
      match s.locals.lookup (nm "i") with
      | some (.val (.word x)) => nlw.toNat - x.toNat
      | _ => 0
    have hbody0 : Cost σ guestCtx ptS182 0 := by
      unfold ptS182 ptS183
      exact cost_seq (cost_store _ _) (cost_assign _ _ _)
    have hkeep : Keeps σ (nm "nl") ptS182 := keepsB_sound (nm "nl") ptS182 (by decide_cbv)
    have hstep : Steps σ (nm "i") (· + 1) ptS182 := by
      have h := stepsB_sound (σ := σ) (nm "i") true ptS182 (by decide_cbv)
      simpa [stepFun] using h
    refine Inv.CostP.mono
      (Inv.CostP.pre
        (AcceptedExactWhileCost.costP_while_exact (I := I) μ (2 ^ 25)
          (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hbody0) ?_ ?_ ?_ ?_)
        (fun s _ hpa => ⟨hpa.2 _ _ (hnl' 0), 0, hpa.2 _ _ (env_set_self _ _ _), Nat.zero_le _⟩))
      (by omega)
    · intro s _ ⟨⟨hnl1, x, hx, hxle⟩, hc⟩ _ hexit
      have hlt := cond_lt_gen (evI_lv hx) (evI_lv hnl1) (by omega) (by omega) hc
      have hnl2 := hkeep s (by rcases hexit with h | h <;> simp [LoopExit, h])
      have hx1 := hstep s x hx hexit
      refine ⟨hnl2.trans hnl1, x + 1, hx1, ?_⟩
      rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]; omega
    · intro s _ ⟨_, x, hx, _⟩ _
      simp only [μ, hx]; omega
    · intro s _ ⟨hnl1, x, hx, hxle⟩ hc
      have hlt := cond_lt_gen (evI_lv hx) (evI_lv hnl1) (by omega) (by omega) hc
      simp only [μ, hx]; omega
    · intro k s _ ⟨⟨hnl1, x, hx, hxle⟩, hc, hk⟩ _ hexit
      have hlt := cond_lt_gen (evI_lv hx) (evI_lv hnl1) (by omega) (by omega) hc
      have hx1 := hstep s x hx hexit
      have hk' : nlw.toNat - x.toNat = k := by simpa [μ, hx] using hk
      have hsucc : (x + 1).toNat = x.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
      have hμ' : μ (evaluateHOLFiniteState s ptS182).2 = nlw.toNat - (x.toNat + 1) := by simp only [μ, hx1, hsucc]
      rw [hμ']; omega
  · unfold ptS166
    refine hn_cloopG (B := Bq) (N := nlw.toNat) hB ?_ ?_ (by omega) ?_
    · intro x s hx hpa hc
      exact cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
    · intro x s hx hpa hc
      exact cond_lt_gen_false (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
    · intro x hx
      exact hn_body2 hBC harr hcl hnlb hsp hnl (Or.inr trivial) x hx

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem ctb5 {RLv l : BitVec 64} (hP : TlPre K) (hQT : LocIns QT)
    (hz : Z (K.E.bo + BitVec.ofNat 64 72) ∧ ref (K.E.bo + BitVec.ofNat 64 72) = RLv)
    (hRL : ∃ o ∈ K.E.Γ0, o.base = RLv ∧ o.ty = tLSTh)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hrl : En (nm "rl") = none) (hsl : En (nm "stable_logs") = some (.val (.word l)))
    (hk : CW' (PAg (TLB K ref Z O) En) ptS168 (cbd ptS168) QT) :
    CW' (PAg (TLB K ref Z O) En) ptS165 (cbd ptS165) QT := by
  unfold ptS165
  refine cw_decCallKT (locIns_resIns hQT _)
    ((sumSpecA_relX lstPushSpec).and (funSpec_pt_gw_all guestCtx_code push_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have h72s : rd s.memory (K.E.bo + BitVec.ofNat 64 72) = RLv := by
    rw [hr.keep _ hz.1, hz.2]
  have hx1' : x1 = .val (.word RLv) := by
    have h := evI_ld (evI_add (evI_gv (tl_glob_bo hr hP.B.hbo)) (evI_cw s 72))
    have h2 := h x1 hx1
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (K.E.bo + BitVec.ofNat 64 72))) = _
    rw [h72s]
  have hx2' : x2 = .val (.word (BitVec.ofNat 64 8)) := (evI_cw s 8) x2 hx2
  subst hx1' hx2'
  obtain ⟨Γ', p', L, w, x, k, hL, hLb, hLt, hc, hLpR, hLpV, hrun, hv, hx, hxAh, hk', hw, hkeq⟩ :=
    push_core hRL (fun a ha => by obtain ⟨o, ho, ht, j, hj, he⟩ := hBC a ha; exact ⟨o, ho, Or.inl ht, j, hj, he⟩) hr hR hgl
  subst hv
  subst hw
  subst hkeq
  have hr1 : TlS K.A ref Z O (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }) Γ' p' :=
    tl_set hrun _ _
  have hlk1 : LKE (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))))
      (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }) :=
    lke_set (lke_restore hlk) _ _
  have hslotlk : (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }).locals.lookup
      (nm "rl") = some (.val (.word (x.cell (lN s.memory L).toNat))) := lk_set_self _ _ _
  have hsll : (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat)))) (nm "stable_logs") = some (.val (.word l)) := by
    rw [env_set_ne _ _ (by decide)]; exact hsl
  have hbl_st : BoLogsImp K Γ' st p' ∧
      (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → x.base ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40))) := by
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    have hord := tl_ord hr
    have hLay := tl_layout hr
    have hord' := tl_ord hrun
    have hLay' := tl_layout hrun
    have hac : ∀ a, ArgCells HtabEntries.lpSigA.params [.val (.word RLv), .val (.word (BitVec.ofNat 64 8))] a →
        ¬ ProtCell guestC Γ a := by
      rintro a ⟨i, w, -, ⟨n, hn, -⟩ | ⟨j, c', d, x, hn, -, -⟩⟩ <;>
        (have := List.mem_of_getElem? hn; simp [HtabEntries.lpSigA] at this)
    have hkeep : ∀ o ∈ Γ, o.base ≠ RLv → ∀ j, o.HasSlot j → (guestC.ty o.ty).slot j = .prot →
        rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
      intro o ho hne j hj hpr
      have hpc : ProtCell guestC Γ (o.cell j) := ⟨o, ho, j, hj, hpr, rfl⟩
      have hm := sumCore_protW (PW := fun a => ¬ InO o a) hc hGe hac
        (fun a _ ⟨_, L', hL', hL't, hL'b, hlc⟩ hin => by
          simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hL'b
          have hEq : L' = L := base_eq (gamOK_of_layout hLay) hL hL' (hL'b.symm.trans hLb.symm)
          subst L'
          have key : ∀ m, m < 3 → a = L.cell m → False := fun m hm ha => by
            have hcm := HtabEntries.lst_slot hLay hL (by rw [hLt]; decide) hm
            have hrange : InO L a := ha ▸ inO_cell hord hLay hL (k := 8 * m) (by unfold Obj.HasSlot at hcm; omega)
            have := gam_eq (gamOK_of_layout hLay) ho hL (n := a.toNat) hin.1 hin.2 hrange.1 hrange.2
            subst this; exact hne hLb
          rcases hlc with ha | ha | ha
          · exact key 0 (by omega) ha
          · exact key 1 (by omega) ha
          · exact key 2 (by omega) ha)
        _ hpc (fun hn => hn (inO_cell hord hLay ho (k := 8 * j) (by unfold Obj.HasSlot at hj; omega)))
      unfold rd; rw [hm]; rfl
    have hkey : ∀ hBL0 : BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo,
        BoLogsOK Γ' st.memory p'.hp K.E.bo ∧ x.base ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      intro hBL0
      have hBL := hbl hBL0
      obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
      have hLrl : L = rl := base_eq (gamOK_of_layout hLay) hrl hL (hLb.trans (h72s.symm.trans hrlb.symm))
      subst hLrl
      have hboNe : ob.base ≠ RLv := fun he => by
        have := base_eq (gamOK_of_layout hLay) hL hob (he.trans hLb.symm)
        subst this; rw [hobt] at hLt; exact absurd hLt (by decide)
      have hlgNe : lg.base ≠ RLv := fun he => hne1 ((hlgb.symm.trans he).trans h72s.symm)
      have hobSz : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
      have hlgSz : 24 ≤ lg.size := lst_size (gamOK_of_layout hLay) hlg (by rw [hlgt]; decide)
      have h40s : rd st.memory (K.E.bo + BitVec.ofNat 64 40) = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by
        have hc5 : ob.cell 5 = K.E.bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb]
        rw [← hc5, hkeep ob hob hboNe 5 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 5), hc5]
      have h72st : rd st.memory (K.E.bo + BitVec.ofNat 64 72) = RLv := by
        have hc9 : ob.cell 9 = K.E.bo + BitVec.ofNat 64 72 := by unfold Obj.cell; rw [hobb]
        rw [← hc9, hkeep ob hob hboNe 9 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 9), hc9, h72s]
      have hlg0s : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) =
          rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        have hc0 : lg.cell 0 = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by unfold Obj.cell; rw [hlgb]; simp
        rw [← hc0, hkeep lg hlg hlgNe 0 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact lst_prot tLSTh (by decide) 0), hc0]
      have hlg1s : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) =
          rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) := by
        have hc1 : lg.cell 1 = rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8 := by unfold Obj.cell; rw [hlgb]; rfl
        rw [← hc1, hkeep lg hlg hlgNe 1 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact lst_prot tLSTh (by decide) 1), hc1]
      obtain ⟨ob', hob', hobb', hobt', -⟩ := hc.2.2.2.1 ob hob
      obtain ⟨lg', hlg', hlgb', hlgt', -⟩ := hc.2.2.2.1 lg hlg
      obtain ⟨rl', hrl', hrlb', hrlt', -⟩ := hc.2.2.2.1 L hL
      obtain ⟨L2, hL2, hL2b, hL2t, hv2, -, x2, hx2, hx2b, -, hx2s⟩ := hLpR
      have hL2eq : L2 = rl' := base_eq (gamOK_of_layout hLay') hrl' hL2 (hL2b.trans hrlb'.symm)
      subst L2
      have hE8 : lstE L.ty = 8 := by rw [hLt]; exact lstE_tLSTh
      have hxbase : x.base = rd st.memory RLv := by
        have hlP : lP st.memory rl' = rd st.memory RLv := by unfold lP Obj.cell; rw [hrlb', hLb]; simp
        have hhi2 := (Struct.obj_bounds hord' hLay' hx2).2.1
        obtain ⟨h1, -, h3⟩ := Bal.lst_elem (x := x2) (E := 8) (by decide) (by decide) (by decide)
          (by rw [hE8] at hx2s; exact hx2s) hhi2 (I := lN s.memory L) (cap := (lN s.memory L).toNat + 1) (by omega)
        have hcell : x.cell (lN s.memory L).toNat = x2.cell (lN s.memory L).toNat := by
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hv2
          rw [hv2, hE8, ← hx2b]; simpa using h3
        obtain ⟨rfl, -⟩ := cell_inj hord' hLay' hx hx2 hk' (by simpa using h1) hcell
        exact hx2b.trans hlP
      obtain ⟨L3, hL3, hL3b, hL3t, hV⟩ := hLpV
      have hL3eq : L3 = rl' := base_eq (gamOK_of_layout hLay') hrl' hL3 (hL3b.trans hrlb'.symm)
      subst L3
      have hL3c0 : rl'.cell 0 = RLv := by unfold Obj.cell; rw [hrlb', hLb]; simp
      have hLc0 : L.cell 0 = RLv := by unfold Obj.cell; rw [hLb]; simp
      have hArrNe : rd st.memory RLv ≠ rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        rcases hV with ⟨hEq, -⟩ | ⟨-, hpos, ⟨hlt64, hunal⟩, -⟩
        · rw [hL3c0, hLc0] at hEq; rw [hEq, ← h72s]; exact hne2.symm
        · rw [hL3c0] at hlt64 hunal
          intro heq
          obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
          obtain ⟨-, -, -, -, -, xlg, hxlg, hxlgb, -, -⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
          have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
            unfold lP Obj.cell; rw [hlgb]; simp
          have hposlg := (hLay.1 xlg hxlg).2.2.1
          have hal : p.Allocated xlg.lo := live_alloc hord hLay hxlg (c := xlg.lo) le_rfl (by unfold Obj.hi Obj.lo; omega)
          have heq' : (rd st.memory RLv).toNat = xlg.lo := by unfold Obj.lo; rw [hxlgb, hlgP, heq]
          dsimp only [callEntryStateHOLFinite] at hpos hunal
          have hEpos : 0 < lstE L.ty * (lN s.memory L).toNat := by rw [hE8]; omega
          exact hunal (rd st.memory RLv).toNat le_rfl (by omega) (heq' ▸ hal)
      have hLogS : ∀ o ∈ Γ, o.ty = tLOG → ∀ j, o.HasSlot j → rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
        intro o ho hot j hj
        have hne : o.base ≠ RLv := fun he => by
          have := base_eq (gamOK_of_layout hLay) hL ho (he.trans hLb.symm)
          subst this; rw [hot] at hLt; exact absurd hLt (by decide)
        exact hkeep o ho hne j hj (by rw [hot]; rfl)
      refine ⟨⟨⟨ob', hob', hobb'.trans hobb, hobt'.trans hobt⟩,
        ⟨lg', hlg', hlgb'.trans (hlgb.trans h40s.symm), hlgt'.trans hlgt⟩,
        ⟨rl', hrl', hrlb'.trans (hLb.trans h72st.symm), hrlt'.trans hLt⟩, ?_,
        by rw [h40s, h72st, ← h72s]; exact hne1,
        by rw [h40s, h72st, hlg0s]; exact hArrNe.symm⟩, by rw [h40s, hlg0s, hxbase]; exact hArrNe⟩
      intro i hi
      rw [h40s, hlg1s] at hi
      rw [h40s, hlg0s]
      obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
      obtain ⟨-, -, -, hNC, -, xlg, hxlg, hxlgb, hxlgT, hxlgS⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
      have hxlgAh : xlg.ty = tLSTAh := by
        rcases hxlgT with h | ⟨hs', -⟩
        · rw [h, hlgt]; rfl
        · rw [hlgt] at hs'; exact absurd hs' (by decide)
      have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        unfold lP Obj.cell; rw [hlgb]; simp
      have hlgN : lN s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) := by
        unfold lN Obj.cell; rw [hlgb]; rfl
      rw [hlgP] at hxlgb; rw [hlgN] at hNC
      have hE8' : lstE lg.ty = 8 := by rw [hlgt]; decide
      rw [hE8'] at hxlgS
      have hslot : xlg.HasSlot i := by unfold Obj.HasSlot; omega
      have hxe : xlg.cell i = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i) := by
        unfold Obj.cell; rw [hxlgb]
      have hxlgNe : xlg.base ≠ RLv := fun he => by
        have := base_eq (gamOK_of_layout hLay) hL hxlg (he.trans hLb.symm)
        subst this; rw [hxlgAh] at hLt; exact absurd hLt (by decide)
      have hel := hkeep xlg hxlg hxlgNe i hslot (lstA_prot (Or.inl hxlgAh) i)
      rw [hxe] at hel; rw [hel]
      exact recOK_keep hc.2.2.2.1 hc.2.2.1.1 hLogS (hrb i hi)
    exact ⟨fun h => (hkey h).1, fun h => (hkey h).2⟩
  unfold ptS167
  refine cw_seqN (P1 := PAg (TLB K ref Z O) (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))))) ?_ ?_
  · refine hoare_store fun s' hs' h1 w' v' mem hw' hv' hmem => ?_
    subst h1
    have hww := (evI_lv hslotlk) _ hw'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hww
    subst hww
    have hv'' := (evI_lv (hlk1 _ _ hsll)) _ hv'
    subst hv''
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    have hnz : ¬ Z (x.cell (lN s.memory L).toNat) :=
      z_ne_cell hr1 (bc_ext hr1 hrun.ext hBC) hx (lstA_not_block (Or.inl hxAh)) hk'
    refine ⟨rfl, ⟨Γ', p', tl_store_gen hr1 hnz (cell_in (tl_ord hr1) (tl_layout hr1) hx hk')
        (G_st_astore hr1.hG hx (Or.inl hxAh) hk' l), ?_⟩, hlk1⟩
    intro hBL0
    have hBL' := hbl_st.1 hBL0
    obtain ⟨⟨ob', hob', hobb', hobt'⟩, ⟨lg', hlg', hlgb', hlgt'⟩, ⟨rl', hrl', hrlb', hrlt'⟩, -⟩ := id hBL'
    have hne_ty : ∀ o ∈ Γ', o.ty ≠ tLSTAh → x.base ≠ o.base := fun o ho hne he => by
      have := base_eq (gamOK_of_layout (tl_layout hrun)) ho hx he
      subst this; exact hne hxAh
    exact boLogs_upd_obj hrun.hG hrun.hp hBL' hx hk'
      (hobb' ▸ hne_ty ob' hob' (by rw [hobt']; decide))
      (hlgb' ▸ hne_ty lg' hlg' (by rw [hlgt']; decide))
      (hrlb' ▸ hne_ty rl' hrl' (by rw [hrlt']; decide))
      (hbl_st.2 hBL0) (by rw [hxAh]; decide) l
  · refine cw_pre hk ?_
    intro t _ ht
    exact pag_mono ht (env_mono_set hrl _) (fun s h => h)

end

end InitECandidate.Solver.MemSafe.PtC
