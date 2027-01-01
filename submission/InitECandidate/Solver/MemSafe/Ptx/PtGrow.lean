import InitECandidate.Solver.MemSafe.Ptx.PtZ2
import InitECandidate.Solver.MemSafe.D0.Sd11
import InitECandidate.Solver.Improvements.HeapCharge.FreshTxHeap

/-!
# Heap growth of the transaction walk

The transaction environment takes 200 bytes, followed by at least 8 bytes for the access-list address
array and 176 bytes for the message. The two warm tables occupy 4248 and 1720 bytes. The 96-byte
output record of `process_message_call` is fresh at call entry and lives below the final heap pointer.
These allocations account for at least 6448 bytes after `state_fresh_tx`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

/-- **`var rn = htab_new(KL, CP); k`** with the heap growth: if the heap pointer is at least `c` before the
call, it is at least `c + footprint KL CP` after. -/
theorem hdecHtabNewG {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rn : MlS} {KL CP th c c' : Nat} {k : ProgHOL 64} (hQT : ResIns rn QT)
    (hf : CSumm σ guestCtx guestC (HR σ) (nm "htab_new") ⟨[.eq KL, .eq CP], [.fits (.ptr th)], [], true⟩ [])
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hKL : KL ≤ 2 ^ 16) (hCP : CP ≤ 2 ^ 20)
    (hF : c' ≤ c + Spec.Inv.footprint (BitVec.ofNat 64 KL) (BitVec.ofNat 64 CP))
    (hc : ∀ (s : State σ) D Γ p, PtRun D E.Γ0 E.s0 E.p0 Γ s p → HoldsAll E.p0 Γ p s S → c ≤ p.hp)
    (hk : ∀ w : BitVec 64, Hoare σ guestCtx (PA E (En.set rn (.val (.word w)))
      (addF S [Fct.obj w th 0, Fct.hpge c'])) k QT) :
    Hoare σ guestCtx (PA E En S) (.decCall rn .one (nm "htab_new") [cw KL, cw CP] k) QT := by
  refine hdecCallC2 hQT hf (callOK_eq2 hGl th) (Spec.Inv.funSpec_htab_new_heap_exact guestCtx_code)
    (fun v f => ∃ w, v = .val (.word w) ∧ (f = Fct.obj w th 0 ∨ f = Fct.hpge c')) ?_ ?_
  · intro s vs callee v st D Γ Γ' p p' hpa hvs hr hL hstep hrun hc' hR2 hsh f ⟨w, hv, hf'⟩
    subst hv
    rcases hf' with rfl | rfl
    · have hret := hc'.2.2.2.2.2.2.2.2.2 _ rfl 0 (RT.fits (.ptr th)) w rfl (by simp [flattenHOL])
      obtain ⟨o, ho, hb, ht⟩ := hret
      exact ⟨o, ho, hb, ht, Nat.zero_le _⟩
    · have hcp := hc s D Γ p hr hL
      have hvs' := D0.evs_cw2 hvs
      have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p :=
        (ptrsOf_congr rfl).trans (ptRun_ptrs hr)
      obtain ⟨H0, hH, hH0, hle, h8⟩ := FreshTxHeap.A.frontier_of_ptrs hpe (ptRun_ord hr)
      have hKL' : (BitVec.ofNat 64 KL).toNat ≤ 2 ^ 16 := by
        rw [BitVec.toNat_ofNat]; exact le_trans (Nat.mod_le _ _) hKL
      have hCP' : (BitVec.ofNat 64 CP).toNat ≤ 2 ^ 20 := by
        rw [BitVec.toNat_ofNat]; exact le_trans (Nat.mod_le _ _) hCP
      obtain ⟨H1, hH1, hH1e, hH1le, hH18⟩ := hR2 _ _ H0 hvs' hH (by rw [hH0]; exact hle) (by rw [hH0]; exact h8)
        hKL' hCP' _ rfl
      have hF1 : FreshTxHeap.A.Frontier (H1.toNat) { st with locals := s.locals } := ⟨H1, hH1, rfl, hH1le, hH18⟩
      have hp' := FreshTxHeap.A.frontier_eq_hp hstep.hp' hF1
      show c' ≤ p'.hp
      omega
  · intro v hsh
    obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
    refine hoare_pre (hk w) fun t _ ht => pa_mono ht (fun x v h => h) ?_
    intro f hf
    rcases hf with hf | hf
    · exact Or.inl hf
    · exact Or.inr ⟨w, rfl, by simpa using hf⟩

/-- A fresh heap block lies above the heap pointer of the anchor. -/
theorem fbuf_start_ge {p0 : Ptrs} {Γ : Gam} {p : Ptrs} {w : BitVec 64} {N : Nat}
    (hfb : FreshBuf Γ p0 p w N) (h0 : p0.Ordered) (hord : p.Ordered) (hblk : BlkP w N) (hN : 0 < N) :
    p0.hp ≤ w.toNat := by
  obtain ⟨hw8, hwb, hwe⟩ := hblk
  have hf := (hfb.2 w ⟨hfb.1, by omega, by omega⟩).1
  obtain ⟨o1, o2, o3, o4, o5, o6, o7, o8⟩ := h0
  obtain ⟨q1, q2, q3, q4, q5, q6, q7, q8⟩ := hord
  unfold Fresh at hf
  rcases hf with ⟨h1, -⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> omega

theorem tailPost_hp {K : TlCtx σ} {t : State σ} (h : TailPost K t) :
    ∃ p', ptrsOf t = some p' ∧ K.q0.hp ≤ p'.hp := by
  obtain ⟨Γ', hG, -, hK, -⟩ := h
  obtain ⟨p', hp', hord', -⟩ := hG
  exact ⟨p', hp', (hK K.q0 p' K.hq0 hp' K.ord).1⟩

theorem locIns_ptEndG (E : PtE σ) (c : Nat) :
    LocIns (fun (r : Option (PanSemResultExact 64)) (t : State σ) => r = some (.returned (.val (.word 0))) ∧
      PtEnd E t ∧ ∃ p', ptrsOf t = some p' ∧ c ≤ p'.hp) := by
  intro r t l c' h
  obtain ⟨h1, h2, p', hp', hle⟩ := h
  exact ⟨h1, ptEnd_loc h2 l c', p', (ptrsOf_congr rfl).trans hp', hle⟩

/-- `ptS87` to `ptS104`: the tables `aa` and `ak` and their loops. -/
theorem pt_c10G {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv wm : BitVec 64} {nbl : Nat}
    {L : List (Nat × BitVec 64)}
    (hP : PtPreX E) (hQT : LocIns QT) (K : MsK E En S rp rl buf n CV w wt wa ak nv nkv wm nbl L)
    (hk : ∀ (En' : Env) (S' : FS) (aaw akw : BitVec 64),
      MsK E En' S' rp rl buf n CV w wt wa ak nv nkv wm nbl L →
      En' (nm "aa") = some (.val (.word aaw)) → En' (nm "ak") = some (.val (.word akw)) →
      S' (Fct.obj aaw tHTh20 0) → S' (Fct.obj akw tHTh52 0) →
      S' (Fct.hpge (wm.toNat + 6144)) → (∀ f, S f → S' f) →
      Hoare σ guestCtx (PA E En' S') ptS104 QT) :
    Hoare σ guestCtx (PA E En S) ptS87 QT := by
  obtain ⟨pav, hlook, o0, ho0, hb0, ht0, hsz0, hbd0⟩ := pre_pa hP.toPtPre
  have hnvb : nv.toNat < 2 ^ 58 := nalOK_lt hP.toPtPre K.A.hnv
  have hnkb : nkv.toNat < 2 ^ 58 := nk_bound hP.toPtPre K.A.hnv K.A.hnkv
  unfold ptS87
  refine hdecHtabNewG (c := wm.toNat + 176) (c' := wm.toNat + 4424) (locIns_resIns hQT _) tab_htab_new_20_64
    (fun g ty h => (K.A.C0.gl g ty h).1) (by norm_num) (by norm_num)
    (by have : Spec.Inv.footprint (BitVec.ofNat 64 20) (BitVec.ofNat 64 64) = 4248 := by decide
        omega)
    (fun s D Γ p hr hL => fbuf_end_le hL (ptRun_ord0 hr) (ptRun_ord hr) K.hfbm K.hppm (by norm_num) (by norm_num)) ?_
  intro aaw
  have K1 := msk_setF K (x := nm "aa") (by decide) (by unfold AdV; decide) (by decide) (.val (.word aaw))
    [Fct.obj aaw tHTh20 0, Fct.hpge (wm.toNat + 4424)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl <;> simp [Fct.reads])
  unfold ptS89
  refine hseqN hn_skip ?_
  unfold ptS90
  refine hseqN (hn_hset (th := tHTh20) (n := 20) (m := 24) (kw := w) (csOK_htab_set tHTh20 (by decide))
    tab_htab_set_20 (aaE := nm "aa") (kE := lv (nm "sender")) (env_set_self _ _ _) (Or.inr (by simp)) ?_
    K1.A.C0.bsd (by norm_num) (fun g ty h => (K1.A.C0.gl g ty h).1)) ?_
  · intro s hpa
    exact evI_lv (hpa.2 _ _ K1.A.C0.sd)
  unfold ptS91
  refine hseqN hn_skip ?_
  unfold ptS92
  refine hghostF (Fct.obj pav tB360 360) ?_ ?_
  · intro s hpa D Γ p hr hL
    obtain ⟨o', ho', hb', ht', hs'⟩ := ptRun_ext hr o0 ho0
    exact ⟨o', ho', hb'.trans hb0, ht'.trans ht0, le_trans hsz0 hs'⟩
  refine hghostF (Fct.prop (pav.toNat + 360 ≤ heapEnd)) (fun s hpa D Γ p hr hL => hbd0) ?_
  refine hseqN (hassignS (w' := 0) (fun s hpa v hv => evI_cw s 0 v hv)) ?_
  unfold ptS93
  have hGl2 : ∀ g ty, (addF (addF (addF S [Fct.obj aaw tHTh20 0, Fct.hpge (wm.toNat + 4424)]) [Fct.obj pav tB360 360])
      [Fct.prop (pav.toNat + 360 ≤ heapEnd)]) (Fct.gobj g ty) → cW.contains g = false :=
    hgl_addF (hgl_addF (hgl_addF (fun g ty h => (K.A.C0.gl g ty h).1) (by simp)) (by simp)) (by simp)
  refine hseqN (pt_loopA (aaw := aaw) (pav := pav) (En := En.set (nm "aa") (.val (.word aaw)))
    (env_set_self _ _ _) (Or.inl (Or.inl (Or.inr (by simp)))) (Or.inl (Or.inr (by simp))) (Or.inr (by simp))
    (fun En' s hpa => pa_glob_pav hlook s hpa) hGl2) ?_
  unfold ptS94
  refine hseqN (hn_post (hassignS (w' := 0) (fun s hpa v hv => evI_cw s 0 v hv))
    (fun t _ h => by rwa [env_set_set] at h)) ?_
  unfold ptS96
  have e_wa : (En.set (nm "aa") (.val (.word aaw))) (nm "al_addrs") = some (.val (.word wa)) := by
    rw [env_set_ne _ _ (by decide)]; exact K.A.hwa
  have e_nal : (En.set (nm "aa") (.val (.word aaw))) (nm "nal") = some (.val (.word nv)) := by
    rw [env_set_ne _ _ (by decide)]; exact K.A.hnal
  refine hseqN (pt_loopB (aaw := aaw) (wa := wa) (nv := nv) (nbl := nbl) (env_set_self _ _ _) e_wa e_nal
    (by omega) (Or.inl (Or.inl (Or.inr (by simp)))) (Or.inl (Or.inl (Or.inl K.A.harrf))) hGl2) ?_
  unfold ptS97
  refine hseqN hn_skip ?_
  unfold ptS99
  refine hdecHtabNewG (c := wm.toNat + 4424) (c' := wm.toNat + 6144) (locIns_resIns hQT _) tab_htab_new_52_16 hGl2
    (by norm_num) (by norm_num)
    (by have : Spec.Inv.footprint (BitVec.ofNat 64 52) (BitVec.ofNat 64 16) = 1720 := by decide
        omega)
    (fun s D Γ p hr hL => hL (Fct.hpge (wm.toNat + 4424)) (Or.inl (Or.inl (Or.inr (by simp))))) ?_
  intro akw
  unfold ptS100
  refine hseqN (hassignS (w' := 0) (fun s hpa v hv => evI_cw s 0 v hv)) ?_
  unfold ptS101
  have e_al : ((((En.set (nm "aa") (.val (.word aaw))).set (nm "i")
      (.val (.word (BitVec.ofNat 64 (nv.toNat + 1))))).set (nm "ak") (.val (.word akw)))) (nm "al_keys")
      = some (.val (.word ak)) := by
    rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; exact K.A.hak
  have e_nk : ((((En.set (nm "aa") (.val (.word aaw))).set (nm "i")
      (.val (.word (BitVec.ofNat 64 (nv.toNat + 1))))).set (nm "ak") (.val (.word akw)))) (nm "nkeys")
      = some (.val (.word nkv)) := by
    rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; exact K.A.hnk
  refine hseqN (pt_loopC (akw := akw) (ak := ak) (nkv := nkv) (env_set_self _ _ _) e_al e_nk (by omega)
    (Or.inr (by simp)) (Or.inl (Or.inl (Or.inl (Or.inl K.A.hobj)))) (Or.inl (Or.inl (Or.inl (Or.inl K.A.hppk))))
    (hgl_addF hGl2 (by simp))) ?_
  unfold ptS102
  refine hseqN hn_skip ?_
  refine hk _ _ aaw akw (msk_gen K (Lf := [Fct.obj aaw tHTh20 0, Fct.hpge (wm.toNat + 4424), Fct.obj pav tB360 360,
      Fct.prop (pav.toNat + 360 ≤ heapEnd), Fct.obj akw tHTh52 0, Fct.hpge (wm.toNat + 6144)]) ?_ ?_ ?_ ?_ ?_)
    ?_ ?_ ?_ ?_ (Or.inr (by simp)) (fun f hf => Or.inl (Or.inl (Or.inl (Or.inl hf))))
  · intro y hy u h
    obtain ⟨h1, h2, h3⟩ := msv_ne3 hy
    rw [env_set_ne _ _ h2, env_set_ne _ _ h3, env_set_ne _ _ h2, env_set_ne _ _ h1]; exact h
  · intro f hf
    exact Or.inl (Or.inl (Or.inl (Or.inl hf)))
  · intro f hf
    rcases hf with (((hf | hf) | hf) | hf) | hf
    · exact Or.inl hf
    · exact Or.inr (by simp at hf ⊢; tauto)
    · exact Or.inr (by simp at hf ⊢; tauto)
    · exact Or.inr (by simp at hf ⊢; tauto)
    · exact Or.inr (by simp at hf ⊢; tauto)
  · intro X hX; simp at hX; rcases hX with rfl | rfl | rfl | rfl | rfl | rfl <;> simp [Fct.reads]
  · exact un_set (un_set (un_set (un_set K.A.C0.un (by decide) _) (by decide) _) (by decide) _) (by decide) _
  · rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; exact env_set_self _ _ _
  · rw [env_set_ne _ _ (by decide)]; exact env_set_self _ _ _
  · exact Or.inl (Or.inl (Or.inl (Or.inr (by simp))))
  · exact Or.inr (by simp)


/-- `ptS104` to `ptS108`: `empty`, the branch on `tx.to`. -/
theorem pt_c11G {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv wm aaw akw : BitVec 64} {nbl : Nat}
    {L : List (Nat × BitVec 64)}
    (hP : PtPre E) (hQT : LocIns QT) (K : MsK E En S rp rl buf n CV w wt wa ak nv nkv wm nbl L)
    (hL : ∀ p ∈ L, p.1 ≤ 40 ∧ p.1 ≠ 32 ∧ p.1 % 8 = 0)
    (haa : En (nm "aa") = some (.val (.word aaw))) (hak' : En (nm "ak") = some (.val (.word akw)))
    (hoa : S (Fct.obj aaw tHTh20 0)) (hoak : S (Fct.obj akw tHTh52 0))
    (hk : ∀ (En' : Env) (S' : FS) (v32 v96 v120 : BitVec 64),
      MsK E En' S' rp rl buf n CV w wt wa ak nv nkv wm nbl ((120, v120) :: (96, v96) :: (32, v32) :: L) →
      En' (nm "aa") = some (.val (.word aaw)) → En' (nm "ak") = some (.val (.word akw)) →
      S' (Fct.obj aaw tHTh20 0) → S' (Fct.obj akw tHTh52 0) →
      S' (Fct.bufok0 v32 20) → S' (Fct.prop (v120.toNat + 63 < 2 ^ 64)) →
      S' (Fct.prop (v96.toNat < 2 ^ 32)) →
      S' (tgtF (rd E.s0.memory (E.tx + BitVec.ofNat 64 152)) v32) → (∀ f, S f → S' f) →
      Hoare σ guestCtx (PA E En' S') ptS108 QT) :
    Hoare σ guestCtx (PA E En S) ptS104 QT := by
  unfold ptS104
  refine hdecAllocF (locIns_resIns hQT _) (e := cw 8) (n := BitVec.ofNat 64 8) (fun s _ => evI_cw s 8)
    (fun g ty h => (K.A.C0.gl g ty h).1) ?_
  intro we
  have K4 := msk_setF K (x := nm "empty") (by decide) (by unfold AdV; decide) (by decide)
    (.val (.word we)) [Fct.fbuf we (BitVec.ofNat 64 8).toNat,
      Fct.prop (we.toNat % 8 = 0 ∧ heapBase ≤ we.toNat ∧ we.toNat + (BitVec.ofNat 64 8).toNat ≤ heapEnd)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl
        · exact benign_fbuf _ _
        · exact benign_prop _)
  have Kp := msk_gen K4 (En' := ((En.set (nm "empty") (.val (.word we))).del (nm "sa")).del (nm "ct"))
    (Lf := []) (S' := addF S [Fct.fbuf we (BitVec.ofNat 64 8).toNat,
      Fct.prop (we.toNat % 8 = 0 ∧ heapBase ≤ we.toNat ∧ we.toNat + (BitVec.ofNat 64 8).toNat ≤ heapEnd)])
    (by intro y hy u h
        obtain ⟨h1, h2⟩ := msv_ne_sact hy
        rw [env_del_ne _ h2, env_del_ne _ h1]; exact h)
    (fun f h => h) (fun f h => Or.inl h) (by intro X hX; simp at hX)
    (by intro y hy
        simp only [Env.del]
        split_ifs <;> first | rfl | exact un_set K.A.C0.un (by decide) _ y hy)
  have hemp : (((En.set (nm "empty") (.val (.word we))).del (nm "sa")).del (nm "ct")) (nm "empty")
      = some (.val (.word we)) := by
    rw [env_del_ne _ (by decide), env_del_ne _ (by decide)]; exact env_set_self _ _ _
  have hsa : (((En.set (nm "empty") (.val (.word we))).del (nm "sa")).del (nm "ct")) (nm "sa") = none := by
    rw [env_del_ne _ (by decide)]; exact env_del_self _ _
  have hct : (((En.set (nm "empty") (.val (.word we))).del (nm "sa")).del (nm "ct")) (nm "ct") = none :=
    env_del_self _ _
  refine hoare_pre (pt_branch hP Kp hL hemp hsa hct ?_) (fun t _ ht => pa_del (pa_del ht _) _)
  intro v32 v96 v120 Kc
  refine hk _ _ v32 v96 v120 Kc ?_ ?_ ?_ ?_ (Or.inl (Or.inl (Or.inl (Or.inl (Or.inl (Or.inl (Or.inr (by simp))))))))
    (Or.inl (Or.inl (Or.inl (Or.inl (Or.inl (Or.inr (by simp))))))) 
    (Or.inl (Or.inl (Or.inl (Or.inl (Or.inr (by simp)))))) (Or.inr (by simp)) ?_
  · rw [env_del_ne _ (by decide), env_del_ne _ (by decide), env_set_ne _ _ (by decide)]; exact haa
  · rw [env_del_ne _ (by decide), env_del_ne _ (by decide), env_set_ne _ _ (by decide)]; exact hak'
  · exact sc_ofS _ _ _ _ _ _ _ (Or.inl hoa)
  · exact sc_ofS _ _ _ _ _ _ _ (Or.inl hoak)
  · exact fun f hf => sc_ofS _ _ _ _ _ _ _ (Or.inl hf)


/-- **The call and the tail.** -/
theorem pt_callG {E : PtE σ} {En : Env} {S : FS} {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)}
    {w wt wa ak nv nkv wm aaw akw v32 v96 v120 mg : BitVec 64} {nbl : Nat} {M : Nat}
    (hP : PtPreX E) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hM : 2 ^ 24 + 2 ≤ M) (hpm : HypPmM σ M) (hpcm : HypPcm σ M) (hR : HypRcpt σ) (hgs : Bal.HGS σ)
    (K : MsK E En S rp rl buf n CV w wt wa ak nv nkv wm nbl (MsL [(40, mg), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)] v32 v96 v120 aaw akw))
    (hoa : S (Fct.obj aaw tHTh20 0)) (hoak : S (Fct.obj akw tHTh52 0)) (hb32 : S (Fct.bufok0 v32 20))
    (htg : S (tgtF (rd E.s0.memory (E.tx + BitVec.ofNat 64 152)) v32))
    (hp120 : S (Fct.prop (v120.toNat + 63 < 2 ^ 64))) (hd96 : S (Fct.prop (v96.toNat < 2 ^ 32))) {c : Nat}
    (hcp' : ∀ (s : State σ), PA E En S s → ∀ D Γ p, PtRun D E.Γ0 E.s0 E.p0 Γ s p → HoldsAll E.p0 Γ p s S → c ≤ p.hp + 96) :
    Hoare σ guestCtx (PA E En S) ptS113
      (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t ∧ ∃ p', ptrsOf t = some p' ∧ c ≤ p'.hp) := by
  have hQT := locIns_ptEndG E c
  unfold ptS113
  refine hdecCallK (locIns_resIns hQT _)
    ((pmc_funSpec (hypPm_of_M hpm) hpcm).and (funSpec_pt_gw_all guestCtx_code pmc_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hRs, hgl⟩ hst hsh
  have hcp0 : ∃ p0', ptrsOf s = some p0' ∧ c ≤ p0'.hp + 96 := by
    obtain ⟨⟨D0, Γ0', p0', hr0, -, hL0⟩, -⟩ := id hpa
    exact ⟨p0', ptRun_ptrs hr0, hcp' s hpa D0 Γ0' p0' hr0 hL0⟩
  obtain ⟨D, Γ, p, hrun, hD, hHold, hlk, hfo, htc⟩ := pa_adopt_m K hoa hoak hb32 htg hp120 hd96 (K.h40 mg (by simp [MsL])) hM hpa
  obtain ⟨x, rfl, hx⟩ := evs_single hvs
  have hxw : x = .val (.word wm) := by
    have := hlk _ _ K.hm
    have h2 : ev s (lv (nm "m")) = some (.val (.word wm)) := this
    rw [h2] at hx
    exact (Option.some.inj hx).symm
  subst hxw
  have hrun' : PtRun D E.Γ0 E.s0 E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p :=
    ptRun_loc hrun callee (s.clock - 1)
  have hfo' : FoPre M wm (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) :=
    fopre_loc callee (s.clock - 1) hfo
  obtain ⟨outw, hv, Γ', hG', hkeep, hbk, hout', hev, hcc, hcase, h48, hFreshOut⟩ :=
    hRs _ (ptRun_G hrun') ⟨wm, rfl, hfo', htc⟩ v rfl
  subst hv
  obtain ⟨q, hq, hord, hL, -⟩ := id hG'
  have hpe := ptRun_ptrs hrun'
  have hcp : c ≤ p.hp + 96 := by
    obtain ⟨p0', hp0', hle⟩ := hcp0
    have : p0' = p := Option.some.inj (hp0'.symm.trans (ptRun_ptrs hrun))
    subst this; exact hle
  have hpq : p.hp + 96 ≤ q.hp := by
    obtain ⟨o, ho, hob, hot, hos⟩ := id hout'
    have hreg : (guestC.ty o.ty).region = .heap := by rw [hot]; decide
    have hhi := ((live_of hL ho).1 hreg).2
    unfold Obj.hi at hhi
    rw [hob] at hhi
    have hnew := (hkeep p q hpe hq (ptRun_ord hrun')).2.2 o ho hreg outw
      (by unfold Obj.lo; rw [hob]) (by unfold Obj.hi; rw [hob]; omega)
    rcases hnew with ⟨old, hold, _, _, hlo, hhi'⟩ | hnew
    · exact absurd ⟨old, hold, hlo, hhi'⟩ (hFreshOut outw.toNat le_rfl (by omega))
    · omega
  have hHold' : HoldsAll E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) p (callEntryStateHOLFinite s callee) (SAm S wm) :=
    holdsAll_loc hHold callee (s.clock - 1)
  have hSa : ∀ f, S f → SafeK f → SAm S wm f := fun f hf hs => Or.inl ⟨hf, hs⟩
  have W : WalkEnd E D (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p w rp rl :=
    walkEnd_of hP hrun' hD hHold' rfl (hSa _ K.A.C0.osd trivial) (hSa _ K.A.C0.gl.ts trivial)
      (hSa _ K.A.C0.cv1 trivial) (hSa _ K.A.C0.cv2 trivial) (hSa _ K.A.C0.objE trivial) K.A.C0.bnd hcoinR
  have hglt : ∀ g, cW.contains g = false → st.globals.lookup g =
      (callEntryStateHOLFinite s callee).globals.lookup g := hgl
  have hPre := mk_pre hP.toB hOH W hG' hq hord hL hev hcc hkeep hbk hglt hout' hcase
  have hLink := mk_link hP.toB hOH hrun' hD hq hkeep hbk hG' hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24))
  set Kc := mkCtx E Γ' st q hq hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24)) with hKc
  have hB := hPre.B
  have hstart := tl_start Kc hB.hG hB.hJ hB.hev hB.hcc
  refine hoare_post (hoare_pre (tl_tail hPre hR hgs) ?_) (fun r t _ _ h => ⟨h.1, ⟨Kc, hLink, h.2⟩,
    (tailPost_hp h.2).imp fun p' hp' => ⟨hp'.1, le_trans (le_trans hcp hpq) hp'.2⟩⟩)
  intro t0 _ ht0
  subst ht0
  refine ⟨⟨Kc.E.Γ0, Kc.q0, tl_set (tl_loc hstart s.locals st.clock) (nm "out") _⟩, ?_⟩
  have h1 := lke_set (lke_restore (st := st) hlk) (nm "out") (.val (.word outw))
  refine lke_mono h1 (fun y v hy => ?_)
  have hne1 : nm "index" ≠ nm "out" := by decide
  have hne2 : nm "sender" ≠ nm "out" := by decide
  simp only [EnT0] at hy
  split_ifs at hy with e1 e2 e3
  · cases hy
    rw [e1, env_set_ne _ _ hne1]
    exact K.A.C0.idx
  · cases hy
    rw [e2, env_set_ne _ _ hne2]
    exact K.A.C0.sd
  · cases hy
    rw [e3]
    exact env_set_self _ _ _


theorem chain2G {E : PtE σ} {En : Env} {S : FS}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w a b c : BitVec 64} {pr : List (BitVec 64)}
    {mg rs : BitVec 64} {M : Nat} (hP : PtPreX E) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hM : 2 ^ 24 + 2 ≤ M) (hpm : HypPmM σ M) (hpcm : HypPcm σ M) (hR : HypRcpt σ) (hgs : Bal.HGS σ)
    (hpl : pr.length = 4) (C : Cx3 E En S rp rl buf n CV w a b c pr mg rs) :
    Hoare σ guestCtx (PA E En S) ptS38
      (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t ∧
        ∃ p', ptrsOf t = some p' ∧ E.p0.hp + 6448 ≤ p'.hp) := by
  have hQT := locIns_ptEndG E (E.p0.hp + 6448)
  refine pt_c4a hQT (cyb_of_cx3 C) (by fresh) fun En1 S1 wt C1 => ?_
  refine pt_c4b (wt := wt) (mg := mg) (rs := rs) (pr := pr) hQT C1 (by simp) (by simp) (by simp) (by simp) hpl
    (by simp) (by simp) (by fresh) fun C2 => ?_
  refine pt_c5a hP.toPtPre hQT C2 (by fresh) fun nv hnv C3 => ?_
  refine pt_c5b hP hQT C3 hnv (by simp) (by simp) (by fresh) (by fresh) (by fresh) fun En2 S2 wa C4 => ?_
  refine pt_c6a (nbl := ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat) (wt := wt) (wa := wa) hP hnv
    (nal_n (nalOK_lt hP.toPtPre hnv)) (by simp) C4 (by fresh) (by fresh) fun En3 S3 nkv hnkv C5 => ?_
  refine pt_c6b (ex := []) hQT (nk_bound hP.toPtPre hnv hnkv) C5 (by simp) (by fresh) (by fresh) (by fresh)
    fun En4 S4 ak C6 => ?_
  refine pt_c7 hP hnv hnkv C6 (by simp) (by simp) (by simp) (by fresh) (by fresh) fun C7 => ?_
  have hnbl := nal_n (nalOK_lt hP.toPtPre hnv)
  have K7 : TeK E (LE2 En4 nv nkv) S4 rp rl buf n CV w wt wa ak nv nkv 0 0
      ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat :=
    tek_of_cyb C7 (by simp) (by simp) (by simp) (by simp) (by simp) ⟨a, b, c, by simp⟩ ⟨pr, by simp, hpl⟩
      ⟨mg, by simp, by simp⟩ ⟨rs, by simp⟩ hnv hnbl hnkv (by simp) (by simp) (by simp) (by simp) (by simp) (by simp)
      (by simp) (by simp) (by simp) (by simp) (by simp) (by simp) (by simp [TeRd2, TeRd])
  refine pt_c8a hQT K7 ?_
  refine pt_c8b hP hQT K7 K7.hm144 K7.hm152 fun v1 v2 hc K8 => ?_
  refine pt_c8c hQT K8 fun En9 S9 th K9 hth hobjth => ?_
  -- Before adopting the transaction environment as a typed object, its fresh
  -- buffer witnesses another 200 bytes below the access-list address array.
  by_cases hte : E.p0.hp + 200 ≤ wa.toNat
  case neg =>
    intro u _ hu _
    obtain ⟨⟨D9, Γ9, p9, hr9, _, hL9⟩, _⟩ := hu
    have hte0 : E.p0.hp ≤ wt.toNat :=
      fbuf_start_ge (hL9 _ K9.hfbt) (ptRun_ord0 hr9) (ptRun_ord hr9) (hL9 _ K9.hppt) (by decide)
    have hte1 : wt.toNat + 200 ≤ wa.toNat := hL9 _ K9.hord
    omega
  refine hoare_pre (P := PA E En9 (SAd S9 wt wa _ (nv.toNat + 1))) ?_ (fun t _ ht => pa_adopt_te hP.toPtPre K9 hc ht)
  refine pt_c9 hP hQT (adk_of_tek K9) (rdin_of_tek K9) fun En10 S10 wm mg' hmgE hmgS K10 => ?_
  refine pt_c10G hP hQT K10 fun En11 S11 aaw akw K11 haa hak hoa hoak hhp11 _ => ?_
  have hL : ∀ p ∈ [(40, mg'), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)], p.1 ≤ 40 ∧ p.1 ≠ 32 ∧ p.1 % 8 = 0 := by
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl | rfl <;> norm_num
  refine pt_c11G hP.toPtPre hQT K11 hL haa hak hoa hoak fun En12 S12 v32 v96 v120 K12 haa2 hak2 hoa2 hoak2 hb32 hp120 hd96 htg h12 => ?_
  refine pt_c12 hP.toPtPre K12 hL haa2 hak2 hoa2 hoak2 hb32 hd96 fun S13 K13 hmono => ?_
  have hhp13 := hmono _ (h12 _ hhp11)
  refine pt_callG hP hOH hcoinR hM hpm hpcm hR hgs K13 (hmono _ hoa2) (hmono _ hoak2) (hmono _ hb32) (hmono _ htg) (hmono _ hp120) (hmono _ hd96) ?_
  intro s _ D Γ p hr hL
  have h1 : wm.toNat + 6144 ≤ p.hp := hL _ hhp13
  have h2 : wa.toNat + ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat ≤ wm.toNat := hL _ K13.hordm
  have h4 := K13.A.hnbl
  omega


#print axioms chain2G

end InitECandidate.Solver.MemSafe.Ptx
