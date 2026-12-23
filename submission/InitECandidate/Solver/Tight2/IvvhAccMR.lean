import InitECandidate.Solver.Tight2.IvvhAuth

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp.LcFast (Hspan)
open InitECandidate.Solver.Spec.Mpt.Dec (SlPre FreshFoot SIn ev_rfield_w)
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open InitECandidate.Solver.MemSafe.WaveHelpers hiding heap_ord
open InitECandidate.Solver.MemSafe.MptH
open InitECandidate.Solver.MemSafe.Rec
open PayloadDecoder
open PayloadDecoder.AuthAccFast

variable {σ : Type}

/-! ## 5. `decode_access_list` tight bound (`bAccTight ≈ 8.48 × 10^11`) -/

private theorem ac_inner_MR {a : Act σ} (ha : ActOK a guestCtx) (hcs : AcCS guestCtx a)
    {L0 C Ar K sArr sCnt w1 : BitVec 64} {M1 : Mem} {I : Nat}
    (hK_end : K.toNat + 32 * sCnt.toNat ≤ heapEnd)
    (hdjK_L0 : ∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z →
      ¬ (L0.toNat ≤ z.toNat ∧ z.toNat < L0.toNat + 16 * C.toNat))
    (_hdjK_Ar : ∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z → ¬ Overlap Ar.toNat (24 * C.toNat) z)
    (hK_fr0 : ∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z → ¬ a.p0.Allocated z.toNat) :
    let EK_MR : Gam → Ptrs → Mem → LocalsH → Prop := fun Γ q mem g =>
      MR L0 (16 * C.toNat) M1 Γ q mem g ∧ BlkF K (32 * sCnt.toNat) Γ q
    HoareG σ guestCtx
      (DI a Ar (24 * C.toNat) (fun m => LV (kvS L0 C Ar sArr sCnt K w1 I) m ∧
          ∃ J : BitVec 64, J.toNat ≤ sCnt.toNat ∧ m.lookup (nm "j") = some (Wd J)) EK_MR)
      acInner
      (DQ a Ar (24 * C.toNat) (LV (kvS L0 C Ar sArr sCnt K w1 I)) EK_MR) := by
  intro EK_MR
  have hse := heapEnd_lt64
  have hn32 : (BitVec.ofNat 64 32).toNat = 32 := rfl
  let Lbase := LV (kvS L0 C Ar sArr sCnt K w1 I)
  let Lloop : LocalsH → Prop := fun m => Lbase m ∧ ∃ J : BitVec 64, J.toNat ≤ sCnt.toNat ∧ m.lookup (nm "j") = some (Wd J)
  let Lbody : LocalsH → Prop := fun m => Lbase m ∧ ∃ J : BitVec 64, J.toNat < sCnt.toNat ∧ m.lookup (nm "j") = some (Wd J)
  unfold acInner
  refine hoareG_whileDI ha.hH (Lx := Lbase) ?_ (fun _ _ hD _ => di_mono (fun _ h => h.1) (fun _ _ _ _ h => h) hD)
  refine hoareG_pre (P := DI a Ar (24 * C.toNat) Lbody EK_MR) ?_ ?_
  · refine hoareG_decCallDQ ha hcs.fixed (funSpec_true _) (by simp [txfSig]) (by simp [txfSig])
      (L' := fun v m => Lbody m ∧ ∃ wk : BitVec 64, v = Wd wk ∧ m.lookup (nm "k") = some v)
      (E' := fun _ => EK_MR) (L2 := fun _ => Lloop) (E2 := fun _ => EK_MR)
      (Lf := Lloop) (Ef := EK_MR) ?_ ?_ ?_ ?_ ?_ (fun _ _ _ _ _ h => h)
    · intro _ _ _ _ _ _ _ _ _ _ _ hvs
      exact ⟨argsOK_any (by simp [txfSig]) (by rw [evs_len2 hvs]; rfl),
        fun x hx => absurd hx (argCells_any (by simp [txfSig]))⟩
    · intro s st v ⟨hLb, J, hJ, hj⟩ hsh
      obtain ⟨wk, rfl⟩ := val_of_shapeEq_one' hsh
      refine ⟨⟨lv_set (s := { st with locals := s.locals }) hLb (by simp only [kvS, kvA]; nmne) _,
        J, hJ, by rw [lk_set_ne _ _ (by decide)]; exact hj⟩, wk, rfl, lk_set_self _ _ _⟩
    · intro _ _ _ _ _ Γ Γ' q q' _ _ _ _ he hh hB _ hE co _
      exact ⟨Γ', q', ext_trans he co.ext, co.heap,
        blkF_after (heap_ord hh) (heap_ord co.heap) co.mono co.nf hB,
        mr_call co (fun x hx => absurd hx (argCells_any (by simp [txfSig]))) hE.1,
        blkF_after (heap_ord hh) (heap_ord co.heap) co.mono co.nf hE.2⟩
    · intro v
      refine hoareG_seqDQ (E := EK_MR)
        (hoareG_callDIA ha hcs.mc (funSpec_true _) (by simp [Helpers.sigMemcpy])
          (by simp [Helpers.sigMemcpy]) (E := EK_MR) (E' := EK_MR) ?_ ?_) ?_
      · intro s _ ⟨⟨hLb, J, hJ, hj⟩, wk, hv, hk⟩ _ _ _ _ _ _ hE vs hvs
        rw [hv] at hk
        have hK := lv_get hLb (x := nm "keys") (v := Wd K) (by simp [kvS])
        rw [evs_cons (ev_add2 (ev_lw hK) (ev_mul2 (ev_lw hj) (ev_cw _ 32)))
          (evs_cons (ev_lw hk) (evs_cons (ev_cw _ 32) evs_nil))] at hvs
        cases hvs
        have hJ32 : (J * BitVec.ofNat 64 32).toNat = J.toNat * 32 := by
          rw [BitVec.toNat_mul]; exact Nat.mod_eq_of_lt (by rw [hn32]; omega)
        have hD : (K + J * BitVec.ofNat 64 32).toNat = K.toNat + 32 * J.toNat := by
          rw [BitVec.toNat_add, hJ32]; rw [Nat.mod_eq_of_lt (by omega)]; omega
        refine ⟨Mod.argsOK_mc (bufOK_blk hE.2 (by rw [hD]; omega) (by rw [hD, hn32]; omega)), ?_⟩
        intro x hx
        obtain ⟨o1, o2, o3⟩ := Mod.argCells_mc hx
        have hovK : Overlap K.toNat (32 * sCnt.toNat) x := ⟨o1, by rw [hD] at o2; omega, by rw [hD, hn32] at o3; omega⟩
        exact Or.inr (Or.inr (Or.inl (hK_fr0 x hovK)))
      · intro s _ vs _ _ Γ Γ' q q' _ ⟨⟨hLb, J, hJ, hj⟩, wk, hv, hk⟩ hvs _ co _ hE
        rw [hv] at hk
        have hK := lv_get hLb (x := nm "keys") (v := Wd K) (by simp [kvS])
        rw [evs_cons (ev_add2 (ev_lw hK) (ev_mul2 (ev_lw hj) (ev_cw _ 32)))
          (evs_cons (ev_lw hk) (evs_cons (ev_cw _ 32) evs_nil))] at hvs
        cases hvs
        have hJ32 : (J * BitVec.ofNat 64 32).toNat = J.toNat * 32 := by
          rw [BitVec.toNat_mul]; exact Nat.mod_eq_of_lt (by rw [hn32]; omega)
        have hD : (K + J * BitVec.ofNat 64 32).toNat = K.toNat + 32 * J.toNat := by
          rw [BitVec.toNat_add, hJ32]; rw [Nat.mod_eq_of_lt (by omega)]; omega
        have hArgL0 : ∀ x, ArgCells Helpers.sigMemcpy.params [Wd (K + J * 32#64), Wd wk, Wd 32#64] x →
            ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * C.toNat) := by
          intro x hx
          obtain ⟨o1, o2, o3⟩ := Mod.argCells_mc hx
          exact hdjK_L0 x ⟨o1, by rw [hD] at o2; omega, by rw [hD, hn32] at o3; omega⟩
        exact ⟨mr_call co hArgL0 hE.1, blkF_after (heap_ord co.heap0) (heap_ord co.heap) co.mono co.nf hE.2⟩
      · refine hoareG_assignDI ha.hH ?_
        intro s _ ⟨⟨hLb, J, hJ, hj⟩, _⟩ v' hv'
        rw [ev_add2 (ev_lw hj) (ev_cw _ 1)] at hv'; cases hv'
        have hJ1 : (J + 1#64).toNat = J.toNat + 1 := by
          rw [BitVec.toNat_add]; exact Nat.mod_eq_of_lt (by simp; omega)
        exact ⟨lv_set hLb (by simp only [kvS, kvA]; nmne) _, J + 1#64, by omega, lk_set_self _ _ _⟩
    · intro _ _ _ _ ⟨hLb, J, hJ, hj⟩
      exact ⟨lv_res hLb (by simp only [kvS, kvA]; nmne) _, J, hJ,
        by rw [lookup_resVarEq_ne _ _ (by decide)]; exact hj⟩
  · intro s _ ⟨hD, hc⟩
    obtain ⟨⟨hLb, J, hJ, hj⟩, rest⟩ := hD
    have hsl := lv_get hLb (x := nm "slots") (v := .rStruct [Wd sArr, Wd sCnt]) (by simp [kvS])
    have hlt := lower_true (cmp_true (ev_lw hj) (ev_cnt hsl) hc)
    exact ⟨⟨hLb, J, hlt, hj⟩, rest⟩

private theorem ac_fin_MR {a : Act σ} (ha : ActOK a guestCtx) {L0 C Ar sArr sCnt K w1 : BitVec 64}
    {M1 : Mem} {I : Nat} (hIC : I < C.toNat) (hbig : Ar.toNat + 24 * C.toNat ≤ heapEnd)
    (hdj : ∀ x : BitVec 64, Overlap Ar.toNat (24 * C.toNat) x →
      ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * C.toNat)) :
    HoareG σ guestCtx (DI a Ar (24 * C.toNat) (LV (kvS L0 C Ar sArr sCnt K w1 I)) (MR L0 (16 * C.toNat) M1))
      acFin (DQ a Ar (24 * C.toNat) (LV (kvA L0 C Ar (I + 1))) (MR L0 (16 * C.toNat) M1)) := by
  have hse := heapEnd_lt64
  have hI64 : I < 2 ^ 64 := by omega
  let Lrec := LV ((nm "rec", Wd (Ar + BitVec.ofNat 64 (24 * I))) :: kvS L0 C Ar sArr sCnt K w1 I)
  have hst : ∀ (k : Nat) (hk8 : k % 8 = 0) (hk : k ≤ 16) (ev' : ExpHOL 64) (val : BitVec 64),
      (∀ s : State σ, Lrec s.locals → ev s ev' = some (Wd val)) →
      HoareG σ guestCtx (DI a Ar (24 * C.toNat) Lrec (MR L0 (16 * C.toNat) M1)) (acSt k ev')
        (DQ a Ar (24 * C.toNat) Lrec (MR L0 (16 * C.toNat) M1)) := by
    intro k hk8 hk ev' val hev
    unfold acSt
    refine hoareG_stDIN_MR ha (by omega) hdj ?_
    intro s _ hL w v hw hv
    have hrec := lv_get hL (x := nm "rec") (v := Wd (Ar + BitVec.ofNat 64 (24 * I))) (by simp)
    rw [ev_add2 (ev_lw hrec) (ev_cw _ k), addN] at hw; cases hw
    rw [hev s hL] at hv; cases hv
    refine ⟨3 * I + k / 8, by simp [Wd, flattenHOL]; omega, ?_⟩
    congr 2; omega
  unfold acFin
  refine hoareG_decDQ ha.hH (L' := Lrec) (L2 := LV (kvA L0 C Ar (I + 1))) ?_ ?_
    (fun _ _ _ h => lv_res h (by simp only [kvA]; nmne) _)
  · intro s _ hL v hv
    have hr := lv_get hL (x := nm "recs") (v := Wd Ar) (by simp [kvS, kvA])
    have hi := lv_get hL (x := nm "i") (v := Wd (BitVec.ofNat 64 I)) (by simp [kvS, kvA])
    rw [ev_add2 (ev_lw hr) (ev_mul2 (ev_lw hi) (ev_cw _ 24)), rec_val Ar I hI64] at hv; cases hv
    exact lv_cons hL (by simp only [kvS, kvA]; nmne) _
  · refine hoareG_seqDQ (hst 0 (by norm_num) (by norm_num) (lv (nm "addr")) w1
        (fun s hL => ev_lw (lv_get hL (x := nm "addr") (v := Wd w1) (by simp [kvS]))))
      (hoareG_seqDQ (hst 8 (by norm_num) (by norm_num) (lv (nm "keys")) K
        (fun s hL => ev_lw (lv_get hL (x := nm "keys") (v := Wd K) (by simp [kvS]))))
      (hoareG_seqDQ (hst 16 (by norm_num) (by norm_num) (.rfield 1 (lv (nm "slots"))) sCnt
        (fun s hL => ev_cnt (lv_get hL (x := nm "slots") (v := .rStruct [Wd sArr, Wd sCnt]) (by simp [kvS])))) ?_))
    refine hoareG_assignDI ha.hH ?_
    intro s _ hL v hv
    have hi := lv_get hL (x := nm "i") (v := Wd (BitVec.ofNat 64 I)) (by simp [kvS, kvA])
    rw [ev_add2 (ev_lw hi) (ev_cw _ 1)] at hv; cases hv
    intro q hq
    simp only [kvA, List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl
    · rw [lk_set_ne _ _ (show nm "i" ≠ nm "lst" by decide)]; exact lv_get hL (x := nm "lst") (v := .rStruct [Wd L0, Wd C]) (by simp [kvS, kvA])
    · rw [lk_set_ne _ _ (show nm "i" ≠ nm "recs" by decide)]; exact lv_get hL (x := nm "recs") (v := Wd Ar) (by simp [kvS, kvA])
    · rw [lk_set_self, BitVec.ofNat_add_ofNat]; rfl

theorem ac_loop_MR {a : Act σ} (ha : ActOK a guestCtx) (hcs : AcCS guestCtx a)
    {L0 C Ar : BitVec 64} {M1 : Mem} {I : Nat} (hIC : I < C.toNat)
    (hbig : Ar.toNat + 24 * C.toNat ≤ heapEnd)
    (hdj : ∀ x : BitVec 64, Overlap Ar.toNat (24 * C.toNat) x →
      ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * C.toNat)) :
    HoareG σ guestCtx (DI a Ar (24 * C.toNat) (LV (kvA L0 C Ar I)) (MR L0 (16 * C.toNat) M1))
      acLoop (DQ a Ar (24 * C.toNat) (LV (kvA L0 C Ar (I + 1))) (MR L0 (16 * C.toNat) M1)) := by
  have hse := heapEnd_lt64
  have hSliceRet : FunSpec σ guestCtx (nm "rlp_list_to_slices")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ (arr : ValueHOL 64) (n : BitVec 64),
        v = .rStruct [arr, .val (.word n)] ∧ n.toNat ≤ 15728640) := by
    intro vs body callee rs hl s hs hloc r hr v hv
    subst hv
    exact PayloadDecoder.sliceHeapCount vs body callee rs hl s hs hloc (.returned v) hr v rfl
  let LF := LV (kvA L0 C Ar (I + 1))
  let Em := MR L0 (16 * C.toNat) M1
  -- `acLoop`: `it = rlp_item`; guard; `ent = rlp_list_to_slices`; guard; `addr = tx_fixed_bytes`;
  -- `sl = tx_list_item`; `slots = rlp_list_to_slices`; `keys = alloc`; `j = 0`; `acInner`; `acFin`.
  unfold acLoop acEnt acAddr acSl1 acSlots acKeys
  refine hoareG_decCall_MR ha hcs.item (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    (by simp [rlsSig]) (L' := fun _ => LV (kvA L0 C Ar I)) (L2 := fun _ => LF)
    (fun s st v hL _ => lv_set (s := { st with locals := s.locals }) hL (by simp only [kvA]; nmne) v)
    (fun _ => hoareG_seqDQ (hoareG_guardDI ha.hH) ?_)
    (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _)
  refine hoareG_decCall_MR ha hcs.rls (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    (by simp [rlsSig]) (L' := fun _ => LV (kvA L0 C Ar I)) (L2 := fun _ => LF)
    (fun s st v hL _ => lv_set (s := { st with locals := s.locals }) hL (by simp only [kvA]; nmne) v)
    (fun _ => hoareG_seqDQ (hoareG_guardDI ha.hH) ?_)
    (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _)
  refine hoareG_decCall_MR ha hcs.fixed (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig])
    (by simp [txfSig])
    (L' := fun v m => LV (kvA L0 C Ar I) m ∧ ∃ w1 : BitVec 64, v = Wd w1 ∧ m.lookup (nm "addr") = some v)
    (L2 := fun _ => LF)
    (fun s st v hL hsh => by
      obtain ⟨w1, rfl⟩ := val_of_shapeEq_one' hsh
      exact ⟨lv_set (s := { st with locals := s.locals }) hL (by simp only [kvA]; nmne) _, w1, rfl, lk_set_self _ _ _⟩)
    (fun v => ?_)
    (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _)
  intro s hs ⟨⟨hL, w1, hv, haddr⟩, rest⟩ hg; subst hv
  refine (hoareG_decCall_MR ha hcs.litem (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    (by simp [rlsSig])
    (L' := fun _ => LV ((nm "addr", Wd w1) :: kvA L0 C Ar I)) (L2 := fun _ => LF)
    (fun s st v hL _ => lv_set (s := { st with locals := s.locals }) hL (by simp only [kvA]; nmne) v)
    (fun _ => ?_)
    (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _)) s hs ⟨lv_cons_of_lk hL haddr, rest⟩ hg
  refine hoareG_decCallDQ ha hcs.rls hSliceRet (by simp [rlsSig]) (by simp [rlsSig])
    (L' := fun v m => ∃ sArr sCnt : BitVec 64, v = .rStruct [Wd sArr, Wd sCnt] ∧
      LV (kvQ L0 C Ar sArr sCnt w1 I) m)
    (E' := fun v Γ q mem g => Em Γ q mem g ∧ ∀ sArr sCnt : BitVec 64,
      v = .rStruct [Wd sArr, Wd sCnt] → sCnt.toNat ≤ 15728640)
    (L2 := fun _ => LF) (E2 := fun _ => Em) (Lf := LF) (Ef := Em) ?_ ?_ ?_ ?_
    (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _) (fun _ _ _ _ _ h => h)
  · intro _ _ _ _ _ _ _ _ _ _ _ hvs
    exact ⟨argsOK_any (by simp [rlsSig]) (by rw [evs_len2 hvs]; rfl),
      fun x hx => absurd hx (argCells_any (by simp [rlsSig]))⟩
  · intro s st v hL hsh
    obtain ⟨sArr, sCnt, rfl⟩ := rstruct_of_shape hsh
    exact ⟨sArr, sCnt, rfl, lv_cons (s := { st with locals := s.locals }) hL (by simp only [kvA]; nmne) _⟩
  · intro _ _ _ _ v Γ Γ' q q' _ _ _ hLc he hh hB _ hE co _
    refine ⟨Γ', q', ext_trans he co.ext, co.heap,
      blkF_after (heap_ord hh) (heap_ord co.heap) co.mono co.nf hB,
      mr_call co (fun x hx => absurd hx (argCells_any (by simp [rlsSig]))) hE, ?_⟩
    intro sArr sCnt hv
    obtain ⟨arr', n', hvn, hnle⟩ := hLc v rfl
    rw [hv] at hvn
    simp only [ValueHOL.rStruct.injEq, List.cons.injEq, Wd, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvn
    obtain ⟨-, rfl⟩ := hvn
    exact hnle
  · intro v s hs ⟨⟨sArr, sCnt, hv, hLq⟩, Γ, q, he, hh, hB, hn, hMR, hcntLe⟩ hg
    subst hv
    have hcnt15 : sCnt.toNat ≤ 15728640 := hcntLe sArr sCnt rfl
    have hSZ : (sCnt * BitVec.ofNat 64 32).toNat = 32 * sCnt.toNat := by
      rw [mulN _ _ (by norm_num), ofNat_toNat_lt _ (by omega)]
    refine (hoareG_allocDQ ha hcs.hAS hcs.alloc (SZ := sCnt * BitVec.ofNat 64 32)
      (L' := fun K => LV (kvS L0 C Ar sArr sCnt K w1 I))
      (E' := fun K Γ q mem g => Em Γ q mem g ∧ BlkF K (32 * sCnt.toNat) Γ q ∧
        K.toNat + 32 * sCnt.toNat ≤ heapEnd ∧
        (∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z → ¬ (L0.toNat ≤ z.toNat ∧ z.toNat < L0.toNat + 16 * C.toNat)) ∧
        (∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z → ¬ Overlap Ar.toNat (24 * C.toNat) z) ∧
        (∀ z : BitVec 64, Overlap K.toNat (32 * sCnt.toNat) z → ¬ a.p0.Allocated z.toNat))
      (L2 := fun _ => LF) (E2 := fun _ => Em) (Lf := LF) (Ef := Em) ?_ ?_ ?_ ?_
      (fun _ _ _ _ hm => lv_res hm (by simp only [kvA]; nmne) _) (fun _ _ _ _ _ h => h))
      s hs ⟨hLq, Γ, q, he, hh, hB, hn, hMR⟩ hg
    · intro _ _ hL
      exact ev_mul2 (ev_cnt (lv_get hL (x := nm "slots") (v := .rStruct [Wd sArr, Wd sCnt]) (by simp [kvQ]))) (ev_cw _ 32)
    · intro s' st' K hL
      refine lv_sub (lv_cons (s := { st' with locals := s'.locals }) hL (by simp only [kvQ, kvA]; nmne) (Wd K)) ?_
      intro q' hq'; simp only [kvS, kvQ, List.mem_cons] at hq' ⊢; tauto
    · intro s' st' K Γ1 Γ2 q1 q2 _ _ _ hh1 hB1 _ hMR1 ho
      have hco := coa_of_co ho.co [Wd (sCnt * BitVec.ofNat 64 32)]
      refine ⟨mr_call hco (fun x hx => absurd hx (argCells_any (by simp [allocSig]))) hMR1,
        by have := ho.blk; rwa [hSZ] at this,
        by have := ho.stat.2.1; rwa [hSZ] at this,
        fun z hz ⟨h1, h2⟩ => ho.fresh z (by rw [hSZ]; exact hz) (hMR1.1 z h1 h2).2,
        fun z hz hov => ho.fresh z (by rw [hSZ]; exact hz) (hB1 z hov).2,
        by have := ho.fresh0; simp only [hSZ] at this; exact this⟩
    · intro K s' hs' ⟨hLs, Γ1, q1, he1, hh1, hB1, hn1, hMR1, hBK, hKend, hdjKL, hdjKA, hKfr0⟩ hg'
      refine (hoareG_dec
        (P := DI a Ar (24 * C.toNat) (LV (kvS L0 C Ar sArr sCnt K w1 I))
          (fun Γ q mem g => Em Γ q mem g ∧ BlkF K (32 * sCnt.toNat) Γ q))
        fun s2 _ ⟨hL2, Γ2, q2, he2, hh2, hB2, hn2, hMR2, hBK2⟩ v2 hv2 _ => ?_)
        s' hs' ⟨hLs, Γ1, q1, he1, hh1, hB1, hn1, hMR1, hBK⟩ hg'
      rw [ev_cw] at hv2; cases hv2
      refine hoareG_conseq
        (hoareG_seq (ac_inner_MR ha hcs hKend hdjKL hdjKA hKfr0)
          (fun _ _ _ hr _ h => ⟨fun h0 => absurd h0 hr, h.2⟩)
          (hoareG_pre (ac_fin_MR ha hIC hbig hdj) (fun _ _ h => di_mono (fun _ x => x) (fun _ _ _ _ e => e.1) (h.1 rfl))))
        (fun t _ ht => by
          subst ht
          exact ⟨⟨lv_set hL2 (by simp only [kvS, kvA]; nmne) _, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩,
            Γ2, q2, he2, heap_congr (s := s2) ha.hH rfl rfl rfl rfl hh2, hB2, hn2, hMR2, hBK2⟩)
        (fun _ _ _ _ hq => dq_locals ha.hH (fun m => m.resVarEq (nm "j", s2.locals.lookup (nm "j")))
          (fun _ hm => lv_res hm (by simp only [kvA]; nmne) _) hq)
where
  lv_cons_of_lk {kv : List (MlS × ValueHOL 64)} {m : LocalsH} {x : MlS} {v : ValueHOL 64}
      (h : LV kv m) (hx : m.lookup x = some v) : LV ((x, v) :: kv) m := by
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · exact hx
    · exact h q hq


end InitECandidate.Solver.Tight2
