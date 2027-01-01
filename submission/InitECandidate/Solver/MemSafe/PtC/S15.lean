import InitECandidate.Solver.MemSafe.PtC.S14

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

theorem cchain1 {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hP : PtPre E) (hEnc : HypEncTx σ) (hQT : LocIns QT) (C : Cx0 E En S)
    (hk : ∀ (En' : Env) (S' : FS) (rp rl : BitVec 64) (buf n : Nat) (CV : List (BitVec 64)) (w a b c : BitVec 64)
      (pr : List (BitVec 64)) (mg rs : BitVec 64), AuthImplProp E →
      Cx3 E En' S' rp rl buf n CV w a b c pr mg rs →
      CW' (PA E En' S') ptS38 (cbd ptS38) QT) :
    CW' (PA E En S) ptS0 (cbd ptS0) QT :=
  cpt_c1 hP hEnc hQT C fun rp rl buf n En1 S1 C1 =>
  cpt_c2a hQT C1 fun w En2 S2 C2 =>
  cpt_c3 hP hQT C2 fun En3 S3 a b c pr mg rs hAuth C3 => hk En3 S3 rp rl buf n _ w a b c pr mg rs hAuth C3

theorem cchain2 {E : PtE σ} {En : Env} {S : FS}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w a b c : BitVec 64} {pr : List (BitVec 64)}
    {mg rs : BitVec 64} (hH0 : H0.val ≤ E.p0.hp) (hP : PtPreX E) (hJrn : Eb.HasJournal E.Γ0) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hpm : HypPmM σ (2 ^ 24 + 2)) (hpcm : HypPcm σ (2 ^ 24 + 2)) (hR : HypRcpt σ) (hgs : Bal.HGS σ)
    (hpl : pr.length = 4) (hAuth : AuthImplProp E) (C : Cx3 E En S rp rl buf n CV w a b c pr mg rs) :
    CW' (PA E En S) ptS38 (cbd ptS38) (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t) := by
  have hQT := locIns_ptEnd E
  refine cpt_c4a hQT (cyb_of_cx3 C) (by fresh) fun En1 S1 wt C1 => ?_
  refine cpt_c4b (wt := wt) (mg := mg) (rs := rs) (pr := pr) hQT C1 (by simp) (by simp) (by simp) (by simp) hpl
    (by simp) (by simp) (by fresh) fun C2 => ?_
  refine cpt_c5a hP.toPtPre hQT C2 (by fresh) fun nv hnv hnv4 C3 => ?_
  refine cpt_c5b hP hQT C3 hnv (by simp) (by simp) (by fresh) (by fresh) (by fresh) fun En2 S2 wa C4 => ?_
  refine cpt_c6a (nbl := ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat) (wt := wt) (wa := wa) hP hnv
    (nal_n (nalOK_lt hP.toPtPre hnv)) (by simp) C4 (by fresh) (by fresh) fun En3 S3 nkv hnkv C5 => ?_
  refine cpt_c6b (ex := []) hQT (nk_bound hP.toPtPre hnv hnkv) C5 (by simp) (by fresh) (by fresh) (by fresh)
    fun En4 S4 ak C6 => ?_
  refine cpt_c7 hP hnv hnkv C6 (by simp) (by simp) (by simp) (by fresh) (by fresh) fun C7 => ?_
  have hnbl := nal_n (nalOK_lt hP.toPtPre hnv)
  have K7 : TeK E (LE2 En4 nv nkv) S4 rp rl buf n CV w wt wa ak nv nkv 0 0
      ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat :=
    tek_of_cyb C7 (by simp) (by simp) (by simp) (by simp) (by simp) ⟨a, b, c, by simp⟩ ⟨pr, by simp, hpl⟩
      ⟨mg, by simp, by simp⟩ ⟨rs, by simp⟩ hnv hnbl hnkv (by simp) (by simp) (by simp) (by simp) (by simp) (by simp)
      (by simp) (by simp) (by simp) (by simp) (by simp) (by simp) (by simp [TeRd2, TeRd])
  refine cpt_c8a hQT K7 ?_
  refine cpt_c8b hP hQT K7 K7.hm144 K7.hm152 fun v1 v2 hc K8 => ?_
  refine cpt_c8c hQT K8 fun En9 S9 th K9 hth hobjth => ?_
  let S9' : FS := fun f =>
    SAd S9 wt wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat (nv.toNat + 1) f ∨
      f = Fct.cellv (wt + BitVec.ofNat 64 152) v2
  refine cw_pre_ex fun t _ ht => ?_
  have hv2 : v2.toNat ≤ 2144 := by
    rcases hc with ⟨_, rfl⟩ | ⟨_, rfl, h4⟩
    · decide
    · obtain ⟨⟨_, _, _, _, _, hL⟩, _⟩ := ht
      have hppk : ak.toNat + akN nkv.toNat ≤ heapEnd := (hL _ K9.hppk).2.2
      have hak := akN_ge nkv.toNat
      have hhe : heapEnd = 2952790016 := rfl
      have hnk_lt : nkv.toNat < 2 ^ 30 := by omega
      have hnv_eq : nv = cnt0 E := hnv4 h4
      have hns : nsS E.s0.memory (lst0 E) (cnt0 E).toNat < 2 ^ 30 := by
        rw [← hnv_eq, ← K9.hnkv]; exact hnk_lt
      exact hAuth h4 hns
  have hte_mem : rd t.memory (wt + BitVec.ofNat 64 152) = v2 := by
    obtain ⟨⟨_, _, _, _, _, hL⟩, _⟩ := ht
    exact (hL _ K9.hm152).1
  have had := pa_adopt_te hP.toPtPre K9 (hc.imp id (fun h => ⟨h.1, h.2.1⟩)) ht
  have hpa9' : PA E En9 S9' t := by
    obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := had
    refine ⟨⟨D, Γ, p, hr, hD, fun f hf => ?_⟩, hlk⟩
    rcases hf with hf | rfl
    · exact hL f hf
    · obtain ⟨o, ho, hob, hot, hos⟩ := hL (Fct.obj wt tTE 200) (Or.inr (by simp))
      refine ⟨hte_mem, o, ho, by rw [hot]; decide, 19, by unfold Obj.HasSlot; omega,
        by rw [hot]; decide, by unfold Obj.cell; rw [hob]⟩
  have A0 := adk_of_tek K9
  have A9' : AdK E En9 S9' rp rl buf n ((wt + BitVec.ofNat 64 152) :: CV) w wt wa ak nv nkv
      ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat := by
    refine ⟨⟨A0.C0.tx, A0.C0.idx, A0.C0.enc, A0.C0.sd, Or.inl A0.C0.osd, Or.inl A0.C0.bsd,
      Or.inl A0.C0.obj, Or.inl A0.C0.objE,
      ⟨fun g ty h => h.elim (A0.C0.gl g ty) (fun h => by cases h), Or.inl A0.C0.gl.ts⟩,
      fun ty h => h.elim (A0.C0.nobal ty) (fun h => by cases h),
      Or.inl A0.C0.cv1, Or.inl A0.C0.cv2,
      fun a v h => h.elim (fun h' => List.mem_cons_of_mem _ (A0.C0.cvonly a v h'))
        (fun h' => by cases h'; exact List.mem_cons_self ..),
      A0.C0.bnd, A0.C0.un⟩,
      A0.hte, A0.hwa, A0.hak, A0.hnal, A0.hnk,
      let ⟨mg0, hmg1, hmg2⟩ := A0.hmg; ⟨mg0, hmg1, Or.inl hmg2⟩,
      A0.hrs, A0.hnv, A0.hnbl, A0.hnkv,
      Or.inl A0.hobjte, Or.inl A0.hppa, Or.inl A0.hfba, Or.inl A0.harrf, Or.inl A0.harr1,
      Or.inl A0.hobj, Or.inl A0.hppk⟩
  have hrd9' : RdIn S9' [Fct.arrbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat (nv.toNat + 1) 20,
      Fct.arrbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat 1 20] :=
    fun f hf hy => hf.elim (fun h => rdin_of_tek K9 f h hy) (fun h => Or.inl ⟨wt + BitVec.ofNat 64 152, v2, h⟩)
  refine ⟨PA E En9 S9', hpa9', ?_⟩
  refine cpt_c9 hP hQT A9' hrd9' fun En10 S10 wm mg' hmgE hmgS K10 hmono9 => ?_
  refine cpt_c10 hP hQT K10 fun En11 S11 aaw akw K11 haa hak hoa hoak hmono10 => ?_
  have hL : ∀ p ∈ [(40, mg'), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)], p.1 ≤ 40 ∧ p.1 ≠ 32 ∧ p.1 % 8 = 0 := by
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl | rfl <;> norm_num
  refine cpt_c11 hP.toPtPre hQT K11 hL haa hak hoa hoak fun En12 S12 v32 v96 v120 K12 haa2 hak2 hoa2 hoak2 hb32 hp120 hd96 htg hmono11 => ?_
  refine cpt_c12 hP.toPtPre K12 hL haa2 hak2 hoa2 hoak2 hb32 hd96 fun S13 K13 hmono12 => ?_
  have hcv152 : S13 (Fct.cellv (wt + BitVec.ofNat 64 152) v2) :=
    hmono12 _ (hmono11 _ (hmono10 _ (hmono9 _ (Or.inr rfl))))
  exact cpt_call hH0 hP hJrn hOH hcoinR hpm hpcm hR hgs K13 (hmono12 _ hoa2) (hmono12 _ hoak2) (hmono12 _ hb32)
    (hmono12 _ htg) (hmono12 _ hp120) (hmono12 _ hd96) hcv152 hv2

end InitECandidate.Solver.MemSafe.PtC
