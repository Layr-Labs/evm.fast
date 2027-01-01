import InitECandidate.Solver.MemSafe.PtC.T2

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
variable [H0 : BaseHp]

private theorem eb_decT_g13 {B : State σ → Prop} {En : Env} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hB : BLoc B) {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {w : BitVec 64} (he : ∀ s : State σ, PAg B En s → ∀ v, ev s e = some v → v = .val (.word w))
    (hk : Eb.CW (PAg B (En.set n (.val (.word w)))) body (cbd body) QT) :
    Eb.CW (PAg B En) (.dec n sh e body) (cbd (.dec n sh e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      have := he s hP v hv
      subst this
      exact pag_set hB hP n _,
   hdecT_g hB hQT he hk.2⟩

private theorem amortFrom_seq_incorp {P P1 : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : InitECandidate.Solver.Tight2.AmortHp σ guestCtx P a Ba Ba)
    (hha : HN P a P1)
    (hpot : ∀ s, P s → InitECandidate.Solver.Tight2.hpPotPure s ≤ hpPotVal H0.val)
    (hb : Inv.CostP σ guestCtx P1 b Bb)
    (hhp : ∀ s1, Hoare σ guestCtx (fun s => s = s1 ∧ P1 s) b
      (fun _ t => InitECandidate.Solver.HpAm.hpOf t = InitECandidate.Solver.HpAm.hpOf s1)) :
    AmortFrom H0.val P (.seq a b) (Ba + Bb) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  have hctx := inCtx_eval hs a
  cases ho : evaluateHOLFiniteState s a with
  | mk r1 s1 =>
    simp only [ho] at hctx ⊢
    cases r1 with
    | none =>
      dsimp only
      intro hg2
      have ha1 := (ha s hs hp (by rw [ho]; simp [Good])).1 (Or.inl (by rw [ho]))
      rw [ho] at ha1; dsimp only at ha1
      have hp0 := hpot s hp
      have hP1 := (hha s hs hp (by rw [ho]; simp)).2
      rw [ho] at hP1
      have hb1 := hb s1 hctx hP1 hg2
      refine ⟨fun hN => ?_, fun _ => by omega⟩
      have htrk : Tracked (evaluateHOLFiniteState s1 b).1 := by
        rcases hN with h | ⟨v, h⟩ <;> simp [h]
      have hhp1 := hhp s1 s1 hctx ⟨rfl, hP1⟩ htrk
      have hpeq : InitECandidate.Solver.Tight2.hpPotPure (evaluateHOLFiniteState s1 b).2 =
          InitECandidate.Solver.Tight2.hpPotPure s1 := by
        unfold InitECandidate.Solver.Tight2.hpPotPure; rw [hhp1]
      rw [hpeq]; omega
    | some r =>
      dsimp only
      intro hg1
      cases r with
      | «break» | «continue» | returned _ =>
        have hnone := (hha s hs hp (by rw [ho]; trivial)).1
        rw [ho] at hnone; cases hnone
      | exception _ _ | finalFfi _ =>
        have ha1 := (ha s hs hp (by rw [ho]; exact hg1)).2
          (by rw [ho]; rintro (h | ⟨_, h⟩) <;> cases h)
        rw [ho] at ha1; dsimp only at ha1
        have hp0 := hpot s hp
        refine ⟨fun hN => ?_, fun _ => by omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => exact absurd rfl hg1.1
      | error => exact absurd rfl hg1.2

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

theorem ctl_end (hH0 : H0.val ≤ K.q0.hp) (hJrn : Eb.HasJournal K.E.Γ0) (hP : TlPre K) (hgs : Bal.HGS σ)
    (hBC : ∀ a, Z a → BlkC K a)
    (hblk : ∀ a, BlkC K a → ¬ K.Wt a → Z a ∧ ref a = K.ref0 a)
    (hrc : ∀ (Γ : Gam) (p : Ptrs) (u : State σ), TlS K.A ref Z O u Γ p →
      Z (K.E.rcs + K.E.idx * 16) ∧ Z (K.E.rcs + K.E.idx * 16 + 8) ∧
        Hooks.VInR tVAL Γ (ref (K.E.rcs + K.E.idx * 16)) (ref (K.E.rcs + K.E.idx * 16 + 8)))
    (h80 : Z (K.out + BitVec.ofNat 64 80) ∧ ref (K.out + BitVec.ofNat 64 80) = K.ref0 (K.out + BitVec.ofNat 64 80))
    (h88 : Z (K.out + BitVec.ofNat 64 88) ∧ ref (K.out + BitVec.ofNat 64 88) = K.ref0 (K.out + BitVec.ofNat 64 88))
    (hmv : K.ref0 (K.out + BitVec.ofNat 64 80) ≠ 0 →
      MarkVals (K.ref0 (K.out + BitVec.ofNat 64 80)) (K.ref0 (K.out + BitVec.ofNat 64 88)))
    (hout : En (nm "out") = some (.val (.word K.out))) (hmkv : En (nm "tx_frame_mark") = none) :
    CW' (PAg (TLB K ref Z O) En) ptS170 (cbd ptS170) (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) := by
  have hB := bloc_tlB K ref Z (O := O)
  have hQT := locIns_tail K
  unfold ptS170
  have hinc := amhp_incorp (K := K) (ref := ref) (Z := Z) (O := O) (En := En) hJrn hP hgs (fun a ha => blkC_inl (hBC a ha))
  set mk := K.ref0 (K.out + BitVec.ofNat 64 80) with hmkdef
  set mm := K.ref0 (K.out + BitVec.ofNat 64 88) with hmmdef
  have hmk_ev : ∀ s : State σ, PAg (TLB K ref Z O) En s →
      ∀ v, ev s (.load .one (.op .add [lv (nm "out"), cw 80])) = some v → v = .val (.word mk) := by
    intro s hpa v hv
    obtain ⟨⟨Γ, p, hr, -⟩, hlk⟩ := hpa
    have h1 := evI_ld (evI_add (evI_lv (hlk _ _ hout)) (evI_cw s 80))
    have h2 := h1 v hv
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (K.out + BitVec.ofNat 64 80))) = _
    rw [hr.keep _ h80.1, h80.2]
  have hoL : ∀ x : ValueHOL 64, (En.set (nm "tx_frame_mark") x) (nm "out") = some (.val (.word K.out)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hout
  have releaseCost : CostLeaf ptS174 := by
    have scratch : Shards.finalState.1.lookup (nm "scratch_release") = some 0 := by decide +kernel
    have frame : Shards.finalState.1.lookup (nm "frame_mem_release") = some 0 := by decide +kernel
    have regularScratch : nm "scratch_release" ≠ nm "encode_receipt" := by decide
    have regularFrame : nm "frame_mem_release" ≠ nm "encode_receipt" := by decide
    have regularScratch2 : nm "scratch_release" ≠ nm "recover_sender_with_chain_id" := by decide
    have regularFrame2 : nm "frame_mem_release" ≠ nm "recover_sender_with_chain_id" := by decide
    have regularScratch3 : nm "scratch_release" ≠ nm "encode_transaction" := by decide
    have regularFrame3 : nm "frame_mem_release" ≠ nm "encode_transaction" := by decide
    have regularScratch4 : nm "scratch_release" ≠ nm "check_transaction" := by decide
    have regularFrame4 : nm "frame_mem_release" ≠ nm "check_transaction" := by decide
    have regularScratch4b : nm "scratch_release" ≠ nm "validate_transaction" := by decide
    have regularFrame4b : nm "frame_mem_release" ≠ nm "validate_transaction" := by decide
    have regularScratch5 : nm "scratch_release" ≠ nm "calculate_blob_gas_price" := by decide
    have regularFrame5 : nm "frame_mem_release" ≠ nm "calculate_blob_gas_price" := by decide
    have regularScratch6 : nm "scratch_release" ≠ nm "increment_nonce" := by decide
    have regularFrame6 : nm "frame_mem_release" ≠ nm "increment_nonce" := by decide
    have regularScratch7 : nm "scratch_release" ≠ nm "set_account_balance" := by decide
    have regularFrame7 : nm "frame_mem_release" ≠ nm "set_account_balance" := by decide
    have regularScratch8 : nm "scratch_release" ≠ nm "create_ether" := by decide
    have regularFrame8 : nm "frame_mem_release" ≠ nm "create_ether" := by decide
    have regularScratch9 : nm "scratch_release" ≠ nm "get_account" := by decide
    have regularFrame9 : nm "frame_mem_release" ≠ nm "get_account" := by decide
    refine Or.inr ?_
    simp only [ptS174, ptS175, callD, InitECandidate.Solver.Walk.costFinH23, InitECandidate.Solver.Walk.tblH23,
      Wg.costFin, costA, cbd, tbl, scratch, frame,
      if_neg regularScratch, if_neg regularFrame, if_neg regularScratch2, if_neg regularFrame2, if_neg regularScratch3, if_neg regularFrame3, if_neg regularScratch4, if_neg regularFrame4,
      if_neg regularScratch4b, if_neg regularFrame4b,
      if_neg regularScratch5, if_neg regularFrame5, if_neg regularScratch6, if_neg regularFrame6, if_neg regularScratch7, if_neg regularFrame7, if_neg regularScratch8, if_neg regularFrame8,
      if_neg regularScratch9, if_neg regularFrame9, Option.map_some,
      Option.getD_some]
    cases InitECandidate.Solver.Walk.hFind23 (nm "scratch_release") <;>
      cases InitECandidate.Solver.Walk.hFind23 (nm "frame_mem_release") <;> rfl
  have h174_hp : ∀ s0 : State σ,
      Hoare σ guestCtx (fun s => PAg (TLB K ref Z O) (En.set (nm "tx_frame_mark") (.val (.word mk))) s ∧
        InitECandidate.Solver.HpAm.hpOf s = InitECandidate.Solver.HpAm.hpOf s0)
        ptS174 (fun r t => r = none ∧ TailPost K t ∧
          InitECandidate.Solver.HpAm.hpOf t = InitECandidate.Solver.HpAm.hpOf s0) := by
    intro s0
    unfold ptS174
    refine hn_ite ?_ ?_
    · refine hoare_of_eq' fun s hs ⟨⟨hpa, hhp0⟩, hc⟩ => ?_
      obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
      have hmid := tailMid_of_tl hP hr hbl hblk (hrc Γ p s hr)
      have hmk0 : s.locals.lookup (nm "tx_frame_mark") = some (.val (.word mk)) := hlk _ _ (env_set_self _ _ _)
      have hout0 : s.locals.lookup (nm "out") = some (.val (.word K.out)) := hlk _ _ (hoL _)
      have hm80 : rd s.memory (K.out + BitVec.ofNat 64 80) = mk := by rw [hr.keep _ h80.1, h80.2]
      have hm88 : rd s.memory (K.out + BitVec.ofNat 64 88) = mm := by rw [hr.keep _ h88.1, h88.2]
      have hmkne : mk ≠ 0 := cond_ne_gen (evI_lv hmk0) (evI_cw s 0) hc
      have hrel := hoare_rel (Γ := keepG Γ) (u0 := s) hmid.hG hmid.heap hout0 hmk0 hm80 hm88 (hmv hmkne)
      refine hoare_post hrel fun r t _ _ h => ⟨h.1, tailPost_rel hmid h.2, ?_⟩
      obtain ⟨p0, p1, hp0, hp1, hpeq⟩ := h.2.2.2.1
      rw [InitECandidate.Solver.HpAm.hpOf_of hp1, hpeq, ← InitECandidate.Solver.HpAm.hpOf_of hp0, hhp0]
    · refine hoare_skip fun s hs ⟨⟨hpa, hhp0⟩, hc⟩ => ⟨rfl, ?_, hhp0⟩
      obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
      exact tailPost_of_mid (tailMid_of_tl hP hr hbl hblk (hrc Γ p s hr))
  have h172_cw : Eb.CW (PAg (TLB K ref Z O) En) ptS172 (cbd ptS172)
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) := by
    unfold ptS172
    refine eb_decT_g13 hB (locIns_resIns hQT _) (w := mk) hmk_ev ?_
    unfold ptS173
    refine Eb.cw_seq (cw_hnN (hc := releaseCost)
      (hoare_of_eq' fun s0 _ hp =>
        hoare_pre (hoare_post (h174_hp s0) fun _ _ _ _ h => ⟨h.1, h.2.1⟩)
          (fun t _ ht => ⟨by subst ht; exact hp, by subst ht; rfl⟩))) ?_
    · refine cw_leafN (hoare_return fun s hs hp v hv => ?_)
      have hv0 : v = .val (.word 0) := (evI_cw s 0) v hv
      subst hv0
      exact ⟨rfl, tailPost_loc hp s.locals s.clock⟩
  have h172_hp : ∀ s1 : State σ,
      Hoare σ guestCtx (fun s => s = s1 ∧ PAg (TLB K ref Z O) En s) ptS172
        (fun _ t => InitECandidate.Solver.HpAm.hpOf t = InitECandidate.Solver.HpAm.hpOf s1) := by
    intro s1
    unfold ptS172
    refine hoare_pre (hdecT_g (B := fun s => TLB K ref Z O s ∧ InitECandidate.Solver.HpAm.hpOf s = InitECandidate.Solver.HpAm.hpOf s1)
      (fun t l c ⟨h1, h2⟩ => ⟨hB t l c h1, h2⟩)
      (fun _ t _ h => h) (w := mk) (fun s hpa v hv => hmk_ev s ⟨hpa.1.1, hpa.2⟩ v hv) ?_)
      (fun s _ ⟨hs1, hpa⟩ => ⟨⟨hpa.1, by rw [hs1]⟩, hpa.2⟩)
    unfold ptS173
    refine hoare_seqP (hoare_pre (h174_hp s1) fun s _ ⟨⟨h1, h2⟩, h3⟩ => ⟨⟨h1, h3⟩, h2⟩) ?_
    refine hoare_return fun s _ ⟨_, hhp⟩ _ _ => hhp
  refine ⟨amortFrom_seq_incorp hinc.1 hinc.2 ?_ h172_cw.1 h172_hp, hoare_seqP hinc.2 h172_cw.2⟩
  intro s ⟨⟨Γ, p, hr, _⟩, _⟩
  unfold InitECandidate.Solver.Tight2.hpPotPure hpPotVal
  rw [InitECandidate.Solver.HpAm.hpOf_of hr.hp]
  exact Nat.mul_le_mul_left _ (Nat.sub_le_sub_left (le_trans hH0 hr.mono.1) _)

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

theorem ctl_g1 {RLv l : BitVec 64} (hH0 : H0.val ≤ K.q0.hp) (hJrn : Eb.HasJournal K.E.Γ0) (hP : TlPre K)
    (hDelCnt : K.ref0 (K.out + BitVec.ofNat 64 24) ≠ 0 →
      Inv.CNT K.E.s0.memory (K.ref0 (K.out + BitVec.ofNat 64 24)) ≤ delCap) (hgs : Bal.HGS σ)
    (hBC : ∀ a, Z a → BlkC K a)
    (hblk : ∀ a, BlkC K a → ¬ K.Wt a → Z a ∧ ref a = K.ref0 a)
    (hrc : ∀ (Γ : Gam) (p : Ptrs) (u : State σ), TlS K.A ref Z O u Γ p →
      Z (K.E.rcs + K.E.idx * 16) ∧ Z (K.E.rcs + K.E.idx * 16 + 8) ∧
        Hooks.VInR tVAL Γ (ref (K.E.rcs + K.E.idx * 16)) (ref (K.E.rcs + K.E.idx * 16 + 8)))
    (h80 : Z (K.out + BitVec.ofNat 64 80) ∧ ref (K.out + BitVec.ofNat 64 80) = K.ref0 (K.out + BitVec.ofNat 64 80))
    (h88 : Z (K.out + BitVec.ofNat 64 88) ∧ ref (K.out + BitVec.ofNat 64 88) = K.ref0 (K.out + BitVec.ofNat 64 88))
    (hmv : K.ref0 (K.out + BitVec.ofNat 64 80) ≠ 0 →
      MarkVals (K.ref0 (K.out + BitVec.ofNat 64 80)) (K.ref0 (K.out + BitVec.ofNat 64 88)))
    (h24 : Z (K.out + BitVec.ofNat 64 24) ∧ ref (K.out + BitVec.ofNat 64 24) = K.ref0 (K.out + BitVec.ofNat 64 24))
    (hz72 : Z (K.E.bo + BitVec.ofNat 64 72) ∧ ref (K.E.bo + BitVec.ofNat 64 72) = RLv)
    (hRL : ∃ o ∈ K.E.Γ0, o.base = RLv ∧ o.ty = tLSTh)
    (hout : En (nm "out") = some (.val (.word K.out))) (hrl : En (nm "rl") = none)
    (hsl : En (nm "stable_logs") = some (.val (.word l)))
    (hdel : En (nm "del") = none) (hdcap : En (nm "dcap") = none) (hs : En (nm "s") = none)
    (hmkv : En (nm "tx_frame_mark") = none) :
    CW' (PAg (TLB K ref Z O) En) ptS165 (cbd ptS165) (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) := by
  have hQT := locIns_tail K
  refine ctb5 hP hQT hz72 hRL (fun a ha => blkC_inl (hBC a ha)) hrl hsl ?_
  refine cw_pre (P := PAg (TLB K ref Z O) (En.drop (nm "i"))) ?_ (fun s _ h => pag_drop h _)
  have hne : ∀ y : MlS, y ≠ nm "i" → En.drop (nm "i") y = En y := fun y h => env_drop_ne _ h
  refine ctb6 hP hDelCnt hQT h24 (by rw [hne _ (by decide)]; exact hout) (by rw [hne _ (by decide)]; exact hdel)
    (by rw [hne _ (by decide)]; exact hdcap) (by rw [hne _ (by decide)]; exact hs) (env_drop_none _ _) ?_
  exact ctl_end hH0 hJrn hP hgs hBC hblk hrc h80 h88 hmv (by rw [hne _ (by decide)]; exact hout)
    (by rw [hne _ (by decide)]; exact hmkv)

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {rp rl : BitVec 64} {buf n : Nat}

theorem ctl_g2 {Z2 : BitVec 64 → Prop} {nlw lpw : BitVec 64} (hH0 : H0.val ≤ K.q0.hp) (hJrn : Eb.HasJournal K.E.Γ0) (hP : TlPre K)
    (hDelCnt : K.ref0 (K.out + BitVec.ofNat 64 24) ≠ 0 →
      Inv.CNT K.E.s0.memory (K.ref0 (K.out + BitVec.ofNat 64 24)) ≤ delCap) (hgs : Bal.HGS σ)
    (F : BackF K ref Z rp rl buf n)
    (hZsub : ∀ a, Z a → Z2 a)
    (hBC2 : ∀ a, Z2 a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z2 a ∧ ref a = K.ref0 a)
    (hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))))
    (hx : (⟨BitVec.ofNat 64 buf, tVAL, n⟩ : Obj) ∈ O)
    (hnl : En (nm "nl") = some (.val (.word nlw))) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hlp_var : En (nm "lp") = some (.val (.word lpw)))
    (hslot : En (nm "slot") = none) (hi : En (nm "i") = none) (hcap : En (nm "stable_log_cap") = none)
    (hsl : En (nm "stable_logs") = none) (hlp : En (nm "stable_lp") = none) (hrl : En (nm "rl") = none)
    (hout : En (nm "out") = some (.val (.word K.out)))
    (hdel : En (nm "del") = none) (hdcap : En (nm "dcap") = none) (hs : En (nm "s") = none)
    (hmkv : En (nm "tx_frame_mark") = none) :
    CW' (PAg (TLB K ref Z2 O) (En.set (nm "i") (.val (.word 0)))) ptS155 (cbd ptS155)
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) := by
  have hQT := locIns_tail K
  have hLL : ∃ o ∈ K.E.Γ0, o.base = K.ref0 (K.E.bo + BitVec.ofNat 64 40) ∧ o.ty = tLSTh := hP.B.logsObj
  have hRL : ∃ o ∈ K.E.Γ0, o.base = K.ref0 (K.E.bo + BitVec.ofNat 64 72) ∧ o.ty = tLSTh := hP.B.rlogsObj
  have hZlog : ∀ o ∈ K.E.Γ0, o.ty = tLOG → ∀ k, o.HasSlot k → Z2 (o.cell k) ∧ ref (o.cell k) = K.ref0 (o.cell k) := by
    intro o ho hot k hk
    have hrec : o.ty ∈ recKTys := by rw [hot]; decide
    have hbc : BlkC K (o.cell k) := ⟨o, ho, List.mem_append_right _ hrec, k, hk, by rw [hot]; rfl, rfl⟩
    have hnw : ¬ K.Wt (o.cell k) := fun hw => not_wset_ty hP.B ho (recK_ne hrec).1 (recK_ne hrec).2 hk (K.wt_wset hw)
    obtain ⟨hz, hr⟩ := F.hblk (o.cell k) hbc hnw
    exact ⟨hZsub _ hz, hr⟩
  refine ctb2 hP ⟨hZsub _ F.h40.1, F.h40.2⟩ hLL hBC2 hZlog hZaf hEl hnl hnlb hlp_var hslot hi ?_
  refine cw_pre (P := PAg (TLB K ref Z O) En) ?_
    (fun s _ ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ => ⟨⟨Γ, p, tl_restrict hr hZsub, hbl⟩, hlk⟩)
  refine ctb3a hQT hnl hcap ?_
  set En1 := En.set (nm "stable_log_cap") (.val (.word (capOf nlw))) with hEn1
  have hnl1 : En1 (nm "nl") = some (.val (.word nlw)) := by rw [hEn1]; envne; exact hnl
  have hcap1 : En1 (nm "stable_log_cap") = some (.val (.word (capOf nlw))) := env_set_self _ _ _
  have hsl1 : En1 (nm "stable_logs") = none := by rw [hEn1]; envne; exact hsl
  have hlp1 : En1 (nm "stable_lp") = none := by rw [hEn1]; envne; exact hlp
  have hi1 : En1 (nm "i") = none := by rw [hEn1]; envne; exact hi
  refine ctb3b hP hQT (fun a ha => blkC_inl (F.hBC a ha)) hnl1 hnlb hcap1 hsl1 hlp1 hi1 ?_
  intro l q
  set c := (capOf nlw).toNat with hcdef
  have hxO : (⟨BitVec.ofNat 64 buf, tVAL, n⟩ : Obj) ∈ O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩] := by
    simp [hx]
  have harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩] := by simp
  have hspE : ((En1.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q)))
      (nm "stable_lp") = some (.val (.word q)) := env_set_self _ _ _
  have hnlE : ((En1.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q)))
      (nm "nl") = some (.val (.word nlw)) := by envne; exact hnl1
  refine ctb4 (nlw := nlw) (fun a ha => blkC_inl (F.hBC a ha)) harr capOf_ge hnlb hspE hnlE ?_
  refine ctl_g1 (l := l) hH0 hJrn hP hDelCnt hgs F.hBC F.hblk ?_ F.h80 F.h88 F.hmv F.h24 F.h72 hRL ?_ ?_ ?_ ?_ ?_ ?_ ?_
  · intro Γ p u h
    exact ⟨F.c1.1, F.c2.1, by
      rw [F.c1.2, F.c2.2]
      exact rc_fact h hxO F.rcb.1 F.rcb.2.1 F.rcb.2.2.1 F.rcb.2.2.2⟩
  · envne; exact hout
  · envne; exact hrl
  · envne; exact env_set_self _ _ _
  · envne; exact hdel
  · envne; exact hdcap
  · envne; exact hs
  · envne; exact hmkv

end

section
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {lw rp rl : BitVec 64}
  {buf n : Nat}

theorem ctl_g3 (hH0 : H0.val ≤ K.q0.hp) (hJrn : Eb.HasJournal K.E.Γ0) (hP : TlPre K)
    (hDelCnt : K.ref0 (K.out + BitVec.ofNat 64 24) ≠ 0 →
      Inv.CNT K.E.s0.memory (K.ref0 (K.out + BitVec.ofNat 64 24)) ≤ delCap) (hgs : Bal.HGS σ) (hL : LgOut K ref Z O lw)
    (hrl : 1 ≤ rl.toNat) (hb1 : buf ≤ rp.toNat) (hb2 : rp.toNat + rl.toNat ≤ buf + n) (hb3 : buf + n < 2 ^ 64) :
    CW' (PAg (TL K.A ref Z (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩])) (En3 K lw rp rl)) ptS148 (cbd ptS148) (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) := by
  have hL' := lgOut_O (O' := O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]) (fun o ho => List.mem_append_left _ ho) hL
  have hb32 : Z (K.E.bo + BitVec.ofNat 64 32) ∧ ref (K.E.bo + BitVec.ofNat 64 32) = K.E.rcs := by
    have hk := bo_kc hP (j := 4) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)
    have := hL.hz _ hk.2
    refine ⟨this.1, ?_⟩
    rw [this.2]
    exact hP.B.hrcs
  refine ctb1 hP (locIns_tail K) hL' hb32 ?_
  intro ref2 Z2 nlw lpw hz21 hz2s hc1 hc2 hnl hlp
  let Z3 : BitVec 64 → Prop := fun a => Z2 a ∧ BlkC K a
  let Z3f : BitVec 64 → Prop := fun a => Z2 a ∧ (BlkC K a ∨ ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
  have keyZa : ∀ a, Za K a → Z2 a ∧ ref2 a = K.ref0 a := fun a hza => by
    obtain ⟨hZ, hr⟩ := hL.hz a hza
    obtain ⟨hZ2, hr2⟩ := hz21 a hZ
    exact ⟨hZ2, by rw [hr2, hr]⟩
  have key : ∀ a, BlkC K a → Za K a → Z3 a ∧ ref2 a = K.ref0 a := fun a hb hza => by
    obtain ⟨hZ2, hr2⟩ := keyZa a hza
    exact ⟨⟨hZ2, hb⟩, hr2⟩
  have hbc1 := blk_wt hP (wt_c1 K)
  have hbc2 := blk_wt hP (wt_c2 K)
  have hnb : nlw.toNat ≤ 2 ^ 25 := by rw [hnl]; exact hL.nb
  have F : BackF K ref2 Z3 rp rl buf n :=
    { hBC := fun a ha => ha.2
      hblk := fun a hb hw => key a hb (za_of_blk hb hw)
      c1 := ⟨⟨hc1.1, hbc1⟩, hc1.2⟩
      c2 := ⟨⟨hc2.1, hbc2⟩, hc2.2⟩
      h80 := key _ (out_kc hP (off := 80) (by norm_num) (by norm_num)).1 (out_kc hP (off := 80) (by norm_num) (by norm_num)).2
      h88 := key _ (out_kc hP (off := 88) (by norm_num) (by norm_num)).1 (out_kc hP (off := 88) (by norm_num) (by norm_num)).2
      hmv := hP.mv
      h24 := key _ (out_kc hP (off := 24) (by norm_num) (by norm_num)).1 (out_kc hP (off := 24) (by norm_num) (by norm_num)).2
      h40 := key _ (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).1
        (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
      h72 := key _ (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).1
        (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
      rcb := ⟨hrl, hb1, hb2, hb3⟩ }
  let EnB := ((En3 K lw rp rl).set (nm "nl") (.val (.word nlw))).set (nm "lp") (.val (.word lpw))
  have hZsub : ∀ a, Z3 a → Z3f a := fun a ⟨h1, h2⟩ => ⟨h1, Or.inl h2⟩
  have hBC2 : ∀ a, Z3f a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k := by
    rintro a ⟨-, h | ⟨o, ho, hot, k, hk, hc⟩⟩
    · obtain ⟨o, ho, hot, k, hk, -, hc⟩ := h
      exact ⟨o, ho, Or.inl hot, k, hk, hc⟩
    · exact ⟨o, ho, Or.inr hot, k, hk, hc⟩
  have hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z3f a ∧ ref2 a = K.ref0 a := fun a hza haf => by
    obtain ⟨hZ2, hr2⟩ := keyZa a hza
    exact ⟨⟨hZ2, Or.inr haf⟩, hr2⟩
  have hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))) := fun i hi => by
    rw [hnl] at hi; rw [hlp]; exact hL.el i hi
  obtain ⟨q0, -, -, hLay0⟩ := pre_layoutB hP.B
  have hBL_of_tl : ∀ {s : State σ} {Γ : Gam} {p : Ptrs},
      TlS K.A ref2 Z2 (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]) s Γ p → BoLogsImp K Γ s p := by
    intro s Γ p hr hBL0
    have keepZa : ∀ a, Za K a → rd s.memory a = rd K.E.s0.memory a := fun a hza => by
      obtain ⟨hZ2, hr2⟩ := keyZa a hza
      rw [hr.keep a hZ2, hr2]; rfl
    have hhp : K.q0.hp ≤ p.hp := And.left hr.mono
    refine boLogs_step hP.B.hG hr.ext hhp hBL0 ?_ ?_ ?_ ?_ ?_ ?_
    · exact keepZa _ (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
    · exact keepZa _ (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
    · intro L hL0 _ hLt k hk
      have hLsz : 24 ≤ L.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay0) hL0 (by rw [hLt]; decide)
      have hLk : L.HasSlot k := by unfold Obj.HasSlot; omega
      exact keepZa _ ⟨⟨L, hL0, by rw [hLt]; decide, by rw [hLt]; decide, k, hLk,
        by rw [hLt]; exact Hooks.lst_prot tLSTh (by decide) k, rfl⟩,
        fun hw => not_wset_ty hP.B hL0 (by rw [hLt]; decide) (by rw [hLt]; decide) hLk (K.wt_wset hw)⟩
    · intro R hR0 _ hRt
      have hRsz : 24 ≤ R.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay0) hR0 (by rw [hRt]; decide)
      have hRk : R.HasSlot 0 := by unfold Obj.HasSlot; omega
      exact keepZa _ ⟨⟨R, hR0, by rw [hRt]; decide, by rw [hRt]; decide, 0, hRk,
        by rw [hRt]; exact Hooks.lst_prot tLSTh (by decide) 0, rfl⟩,
        fun hw => not_wset_ty hP.B hR0 (by rw [hRt]; decide) (by rw [hRt]; decide) hRk (K.wt_wset hw)⟩
    · intro x hx0 hxAh _ k hk
      exact keepZa _ ⟨⟨x, hx0, by rw [hxAh]; decide, by rw [hxAh]; decide, k, hk,
        by rw [hxAh]; exact Hooks.lstA_prot (Or.inl rfl) k, rfl⟩,
        fun hw => not_wset_ty hP.B hx0 (by rw [hxAh]; decide) (by rw [hxAh]; decide) hk (K.wt_wset hw)⟩
    · intro o ho0 hot k hk
      exact keepZa _ ⟨⟨o, ho0, by rw [hot]; decide, by rw [hot]; decide, k, hk,
        by rw [hot]; rfl, rfl⟩,
        fun hw => not_wset_ty hP.B ho0 (by rw [hot]; decide) (by rw [hot]; decide) hk (K.wt_wset hw)⟩
  refine cw_pre (ctl_g2 (Z := Z3) (Z2 := Z3f) (En := EnB) (lpw := lpw) hH0 hJrn hP hDelCnt hgs F hZsub hBC2 hZaf hEl
    (List.mem_append_right _ (List.mem_singleton.mpr rfl)) ?_ hnb (env_set_self _ _ _) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_)
    (fun s _ ⟨⟨Γ, p, hr⟩, hlk⟩ => ⟨⟨Γ, p, tl_restrict hr (fun a ⟨h1, _⟩ => h1), hBL_of_tl hr⟩, hlk⟩)
  all_goals first
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide)]; exact env_set_self _ _ _)
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]
       exact en3_none K lw rp rl (by decide) (by decide) (by decide) (by decide) (by decide))
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; unfold En3
       rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]
       exact enT0_out K)

end

theorem ctl_tail {K : TlCtx σ} (hH0 : H0.val ≤ K.q0.hp) (hJrn : Eb.HasJournal K.E.Γ0) (hP : TlPre K)
    (hDelCnt : K.ref0 (K.out + BitVec.ofNat 64 24) ≠ 0 →
      Inv.CNT K.E.s0.memory (K.ref0 (K.out + BitVec.ofNat 64 24)) ≤ delCap) (hR : HypRcpt σ) (hgs : Bal.HGS σ) :
    CW' (PAg (TL K.A K.ref0 (Za K) ([] : List Obj)) (EnT0 K)) ptS114 (cbd ptS114) (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t) :=
  ctl_p1 hP (locIns_tail K) (ctl_p2 hP (ctl_p3 hP (locIns_tail K) (fun ref Z lw hL =>
    ctl_p4 hP hR hL (locIns_tail K) (fun rp rl buf n h1 h2 h3 h4 => ctl_g3 hH0 hJrn hP hDelCnt hgs hL h1 h2 h3 h4))))

end InitECandidate.Solver.MemSafe.PtC
