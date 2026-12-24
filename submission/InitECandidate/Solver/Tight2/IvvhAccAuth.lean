import InitECandidate.Solver.Tight2.IvvhAccMR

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

private theorem acFin_cost0 : Cost σ guestCtx acFin 0 := by
  unfold acFin acSt
  exact (cost_dec (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_assign _ _ _))))).mono (by omega)

def acPerByte : Nat := 340

def acIterContLen (M : Nat) : Nat :=
  1 + riPriceLen M + (1 + lsPriceLen M + (1 + bTxfNorm +
    (1 + txListItemPriceLen M + (1 + lsPriceLen M + (1 + 2 + (M * (bFixedIterContFast + 1) + 0))))))

def bAcLoopExitTight : Nat :=
  1 + riPriceLen Hspan + (1 + lsPriceLen Hspan +
    max (1 + bTxfExit) (1 + bTxfNorm +
      (1 + txListItemPriceLen Hspan + (1 + lsPriceLen Hspan +
        (1 + 2 + (Hspan * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0))))))

def bAccTight : Nat :=
  1 + lsPriceLen Hspan + (1 + 2 + (acPerByte * Hspan + bAcLoopExitTight + 1 + 0))

private def acPhi (M1 : Mem) (L0 C : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => acPerByte * (sumLen M1 L0 C.toNat - sumLen M1 L0 I.toNat)
  | _ => 0

private theorem acKeys_costR {lI : Nat} (hlI_le_span : lI ≤ Hspan) {sArr sCnt : BitVec 64}
    (hsCnt_lI : sCnt.toNat ≤ lI) :
    CostR (fun s : State σ => s.locals.lookup (nm "slots") = some (.rStruct [Wd sArr, Wd sCnt]))
      acKeys
      (1 + 2 + (lI * (bFixedIterContFast + 1) + 0))
      (1 + 2 + (lI * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0)) := by
  have hAllocCost : CalleeCost σ guestCtx (nm "alloc") 2 := cAlloc2
  unfold acKeys
  refine costR_decCallP (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAllocCost)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro u _ _ v6 st6 _ hslots _ _ _
  refine costR_decP fun _ vj _ ht6 hvj _ => ?_
  subst ht6; rw [ev_cw] at hvj; cases hvj
  refine costR_pre
    (fixedBytesLoop_costR (lst := nm "slots") (buf := nm "keys") (i := nm "j") (v := nm "k")
      (cap := lI) (tail := acFin) (by decide) (by decide) (by decide)
      (by unfold Hspan heapEnd heapBase at hlI_le_span; omega) acFin_cost0) ?_
  rintro _ _ rfl
  refine ⟨Wd sArr, sCnt, ?_, hsCnt_lI⟩
  rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
  exact hslots

private theorem acSl1_costR {a : Act σ} (ha : ActOK a guestCtx) (hcs : AcCS guestCtx a)
    {A1 c1 : BitVec 64} {M2 : Mem} {Γ3 : Gam} {q3 : Ptrs} {lI : Nat}
    (hlI_le_span : lI ≤ Hspan) (hA1_end : A1.toNat + 32 ≤ heapEnd)
    (hslot1_le : (rd M2 (A1 + BitVec.ofNat 64 (16 * 1 + 8))).toNat ≤ lI)
    (hslot1_in : heapBase ≤ (rd M2 (A1 + BitVec.ofNat 64 (16 * 1))).toNat ∧
      (rd M2 (A1 + BitVec.ofNat 64 (16 * 1))).toNat + (rd M2 (A1 + BitVec.ofNat 64 (16 * 1 + 8))).toNat ≤ q3.hp)
    {s3 : State σ}
    (hent3 : s3.locals.lookup (nm "ent") = some (.rStruct [Wd A1, Wd c1]))
    (hh3 : Heap a Γ3 q3 s3)
    (hmemA1 : ∀ y : BitVec 64, A1.toNat ≤ y.toNat → y.toNat < A1.toNat + 32 → s3.memory y = M2 y) :
    CostR (fun t => t = s3) acSl1
      (1 + txListItemPriceLen lI + (1 + lsPriceLen lI + (1 + 2 + (lI * (bFixedIterContFast + 1) + 0))))
      (1 + txListItemPriceLen lI + (1 + lsPriceLen lI + (1 + 2 + (lI * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0)))) := by
  have hse := heapEnd_lt64
  have hA1_16 : (A1 + BitVec.ofNat 64 (16 * 1)).toNat = A1.toNat + 16 := tnl _ _ (by omega)
  have hA1_24 : (A1 + BitVec.ofNat 64 (16 * 1 + 8)).toNat = A1.toNat + 24 := tnl _ _ (by omega)
  have hslot1_p : slotP s3.memory A1 1#64 = rd M2 (A1 + BitVec.ofNat 64 (16 * 1)) := by
    rw [(slot1_eq s3.memory A1).1]; exact rd_congr (hmemA1 _ (by omega) (by omega))
  have hslot1_l : slotL s3.memory A1 1#64 = rd M2 (A1 + BitVec.ofNat 64 (16 * 1 + 8)) := by
    rw [(slot1_eq s3.memory A1).2]; exact rd_congr (hmemA1 _ (by omega) (by omega))
  have hslot1_le' : (slotL s3.memory A1 1#64).toNat ≤ lI := by rw [hslot1_l]; exact hslot1_le
  unfold acSl1 acSlots
  -- 4. `sl = tx_list_item(ent.0, 1)`
  refine costR_decCallP (tx_list_item_len lI) ?_
    ((summ_funSpec hcs.litem).and (funSpec_tx_list_item guestCtx_code)) ?_
  · rintro _ _ rfl vs4 hvs4 _
    rw [evs_cons (ev_rfield_w hent3 rfl) (evs_cons (ev_cw _ 1) evs_nil)] at hvs4; cases hvs4
    exact ⟨A1, 1#64, rfl, hslot1_le'⟩
  · intro u3 vs4 cal4 v4 st4 _ hu3 hvs4 hR4p hsh4
    subst u3
    rcases hR4p with ⟨hR4s, hR4⟩
    rw [evs_cons (ev_rfield_w hent3 rfl) (evs_cons (ev_cw _ 1) evs_nil)] at hvs4; cases hvs4
    obtain ⟨slP, slL, rfl⟩ := rstruct_of_shape hsh4
    obtain ⟨Γ4, q4, he4, hh4, hmo4, -, -, -, -⟩ := heap_callM ha hh3 hR4s
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [rlsSig]) rfl)
      (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    have hpe3 : ptrsOf (callEntryStateHOLFinite s3 cal4) = some q3 := hh3.2.1
    have hso4 : SlotOut s3.memory A1 1#64 slP slL :=
      hR4 _ rfl q3 hpe3 (heap_ord hh3) trivial A1 1#64 slP slL rfl rfl
    have hslL_le : slL.toNat ≤ lI := Nat.le_trans hso4.1 hslot1_le'
    have hq4_ge : q3.hp ≤ q4.hp := hmo4.1
    have hq3_end : q3.hp ≤ heapEnd := (heap_ord hh3).2.1
    obtain ⟨hslP_ge, hsl_hi⟩ := hso4.2 (by rw [hslot1_p, hslot1_l]; omega)
    rw [hslot1_p] at hslP_ge
    rw [hslot1_p, hslot1_l] at hsl_hi
    -- 5. `slots = rlp_list_to_slices(sl.0, sl.1)`
    refine costR_decCallP (ls_callee_len lI hlI_le_span) ?_ (freshFoot_rlp_list_to_slices_tile guestCtx_code) ?_
    · rintro _ _ rfl vs5 hvs5 _
      have hsl4 : (setVarHOLFinite (nm "sl") (.rStruct [.val (.word slP), .val (.word slL)])
          { st4 with locals := s3.locals }).locals.lookup (nm "sl") =
          some (.rStruct [.val (.word slP), .val (.word slL)]) := lk_set_self _ _ _
      rw [evs_cons (ev_rfield_w (i := 0) hsl4 rfl) (evs_cons (ev_rfield_w (i := 1) hsl4 rfl) evs_nil)] at hvs5
      cases hvs5
      exact ⟨slP, slL, rfl, by omega, q4, hh4.2.1, heap_ord hh4, by omega, hslL_le⟩
    · intro u4 vs5 cal5 v5 st5 _ hu4 hvs5 hFF5 hsh5
      subst u4
      have hsl4 : (setVarHOLFinite (nm "sl") (.rStruct [.val (.word slP), .val (.word slL)])
          { st4 with locals := s3.locals }).locals.lookup (nm "sl") =
          some (.rStruct [.val (.word slP), .val (.word slL)]) := lk_set_self _ _ _
      rw [evs_cons (ev_rfield_w (i := 0) hsl4 rfl) (evs_cons (ev_rfield_w (i := 1) hsl4 rfl) evs_nil)] at hvs5
      cases hvs5
      obtain ⟨sArr, sCnt, rfl⟩ := rstruct_of_shape hsh5
      have hpe4 : ptrsOf (callEntryStateHOLFinite _ cal5) = some q4 := hh4.2.1
      obtain ⟨q5, _, _, _, -, hQ5⟩ := hFF5 _ rfl q4 hpe4 (heap_ord hh4)
        ⟨slP, slL, rfl, by omega, q4, hpe4, by omega⟩
      obtain ⟨-, -, hrest5⟩ := hQ5 sArr sCnt rfl
      obtain ⟨-, hsCnt_le, -, -⟩ := hrest5 slP slL rfl
      have hsCnt_lI : sCnt.toNat ≤ lI := Nat.le_trans hsCnt_le hslL_le
      refine costR_pre (acKeys_costR (sArr := sArr) hlI_le_span hsCnt_lI) ?_
      rintro _ _ rfl
      exact lk_set_self _ _ _

private theorem acEnt_costR {a : Act σ} (ha : ActOK a guestCtx) (hcs : AcCS guestCtx a)
    {a0 b0 c0 d0 : BitVec 64} {Γ1 : Gam} {q1 : Ptrs} {lI : Nat}
    (hlI_le_span : lI ≤ Hspan) (hb0_ge : heapBase ≤ b0.toNat)
    (hbc0_le : b0.toNat + c0.toNat ≤ q1.hp) (hc0_le : c0.toNat ≤ lI)
    {s1 : State σ}
    (hit1 : s1.locals.lookup (nm "it") = some (.rStruct [Wd a0, Wd b0, Wd c0, Wd d0]))
    (hh1 : Heap a Γ1 q1 s1) :
    CostR (fun t => t = s1) acEnt
      (1 + lsPriceLen lI + (1 + bTxfNorm +
        (1 + txListItemPriceLen lI + (1 + lsPriceLen lI + (1 + 2 + (lI * (bFixedIterContFast + 1) + 0))))))
      (1 + lsPriceLen lI +
        max (1 + bTxfExit) (1 + bTxfNorm +
          (1 + txListItemPriceLen lI + (1 + lsPriceLen lI +
            (1 + 2 + (lI * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0)))))) := by
  have hse := heapEnd_lt64
  unfold acEnt acAddr acG
  -- 2. `ent = rlp_list_to_slices(it.1, it.2)`
  refine costR_decCallP (ls_callee_len lI hlI_le_span) ?_
    ((summ_funSpec hcs.rls).and (freshFoot_rlp_list_to_slices_tile guestCtx_code)) ?_
  · rintro _ _ rfl vs2 hvs2 _
    obtain ⟨-, h1, h2⟩ := ev_it_field hit1
    rw [evs_cons h1 (evs_cons h2 evs_nil)] at hvs2; cases hvs2
    exact ⟨b0, c0, rfl, hb0_ge, q1, hh1.2.1, heap_ord hh1, hbc0_le, hc0_le⟩
  · intro u1 vs2 cal2 v2 st2 _ hu1 hvs2 hR2p hsh2
    subst u1
    rcases hR2p with ⟨hR2, hFF2⟩
    obtain ⟨-, h1, h2⟩ := ev_it_field hit1
    rw [evs_cons h1 (evs_cons h2 evs_nil)] at hvs2; cases hvs2
    obtain ⟨A1, c1, rfl⟩ := rstruct_of_shape hsh2
    obtain ⟨Γ2, q2, he2, hh2, hmo2, hnf2, hnfp2, hmod2, -⟩ := heap_callM ha hh1 hR2
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [rlsSig]) rfl)
      (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    have hpe1 : ptrsOf (callEntryStateHOLFinite s1 cal2) = some q1 := hh1.2.1
    obtain ⟨q2', hq2', _, _, -, hQ2⟩ := hFF2 _ rfl q1 hpe1 (heap_ord hh1)
      ⟨b0, c0, rfl, hb0_ge, q1, hpe1, hbc0_le⟩
    have hq2_eq : q2' = q2 := Option.some.inj (hq2'.symm.trans hh2.2.1)
    subst q2'
    obtain ⟨hA1_ge, hA1_hi, hrest2⟩ := hQ2 A1 c1 rfl
    obtain ⟨hsin2, hc1_le, hsum2, _⟩ := hrest2 b0 c0 rfl
    -- Guard `ent.1 != 2`
    refine costR_seq_guard ?_
    -- 3. `addr = tx_fixed_bytes(ent.0, 0, 20)`
    refine costR_decCallRP tx_fixed_bytes_costR (summ_funSpec hcs.fixed) ?_
    intro s2 vs3 cal3 v3 st3 _ hs2 hvs3 hR3 _
    rcases hs2 with ⟨hs2_eq, hguard2⟩
    have hent : s2.locals.lookup (nm "ent") = some (.rStruct [Wd A1, Wd c1]) := by
      rw [hs2_eq]; exact lk_set_self _ _ _
    have hc1_eq : c1 = 2#64 := by
      have hcmp := cmp_val_false (show ev s2 (.cmp .notEqual (.rfield 1 (lv (nm "ent"))) (cw 2)) = some (.val (.word 0)) from hguard2)
        (ev_cnt hent) (ev_cw _ 2)
      exact ne_false hcmp
    have hc1_2 : c1.toNat = 2 := by rw [hc1_eq]; rfl
    have hA1_end : A1.toNat + 32 ≤ heapEnd := by have := (heap_ord hh2).2.1; rw [hc1_2] at hA1_hi; omega
    have hFzA1 : FzB A1.toNat 32 Γ2 q2 :=
      fzB_arr hh1 hh2 (hnfp2 rfl) (fun _ => hA1_ge (by omega)) (by rw [hc1_2] at hA1_hi; omega)
    have hvs3_len : vs3.length = 3 := evs_len2 hvs3
    have hh2' : Heap a Γ2 q2 s2 := by rw [hs2_eq]; exact heap_congr (s := st2) ha.hH rfl rfl rfl rfl hh2
    obtain ⟨Γ3, q3, he3, hh3, hmo3, hnf3, hnfp3, hmod3, -⟩ := heap_callM ha hh2' hR3
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [txfSig]) (by simpa [txfSig] using hvs3_len.symm))
      (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig])
    have hmemA1 : ∀ y : BitVec 64, A1.toNat ≤ y.toNat → y.toNat < A1.toNat + 32 → st3.memory y = st2.memory y := by
      intro y hy1 hy2
      have h := hmod3 y (notW_of_fz hh2' hFzA1 hy1 hy2) (hFzA1 y hy1 hy2).2
      have hms2 : s2.memory = st2.memory := by rw [hs2_eq]; rfl
      rwa [hms2] at h
    have hslot1_le : (rd st2.memory (A1 + BitVec.ofNat 64 (16 * 1 + 8))).toNat ≤ lI := by
      rw [hc1_2] at hsum2
      simp only [sumLen] at hsum2
      omega
    have hslot1_in0 := hsin2 1 (by omega)
    have hslot1_in : heapBase ≤ (rd st2.memory (A1 + BitVec.ofNat 64 (16 * 1))).toNat ∧
        (rd st2.memory (A1 + BitVec.ofNat 64 (16 * 1))).toNat +
          (rd st2.memory (A1 + BitVec.ofNat 64 (16 * 1 + 8))).toNat ≤ q3.hp := by
      have hq3_ge : q2.hp ≤ q3.hp := hmo3.1
      omega
    have hent3 : (setVarHOLFinite (nm "addr") v3 { st3 with locals := s2.locals }).locals.lookup (nm "ent") =
        some (.rStruct [Wd A1, Wd c1]) := by rw [lk_set_ne _ _ (by decide)]; exact hent
    have hh3' : Heap a Γ3 q3 (setVarHOLFinite (nm "addr") v3 { st3 with locals := s2.locals }) :=
      heap_congr (s := st3) ha.hH rfl rfl rfl rfl hh3
    exact acSl1_costR ha hcs hlI_le_span hA1_end hslot1_le hslot1_in hent3 hh3' hmemA1

private theorem max_le_max' {a b c d : Nat} (h1 : a ≤ c) (h2 : b ≤ d) : max a b ≤ max c d :=
  Nat.max_le.mpr ⟨le_trans h1 (Nat.le_max_left _ _), le_trans h2 (Nat.le_max_right _ _)⟩

private theorem ac_exit_mono {lI : Nat} (hlI : lI ≤ Hspan) :
    1 + riPriceLen lI + (1 + lsPriceLen lI +
      max (1 + bTxfExit) (1 + bTxfNorm +
        (1 + txListItemPriceLen lI + (1 + lsPriceLen lI +
          (1 + 2 + (lI * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0)))))) ≤
    bAcLoopExitTight := by
  have hlc : lcPriceLen lI ≤ lcPriceLen Hspan := by
    unfold lcPriceLen
    exact Nat.add_le_add_right (Nat.add_le_add_right (Nat.mul_le_mul_left _ hlI) 21) 1
  have hri : riPriceLen lI ≤ riPriceLen Hspan := by
    unfold riPriceLen
    have h1 : 1 + ((1 + lcPriceLen lI + 0) + 0) ≤ 1 + ((1 + lcPriceLen Hspan + 0) + 0) :=
      Nat.add_le_add_left (Nat.add_le_add_right (Nat.add_le_add_right (Nat.add_le_add_left hlc 1) 0) 0) 1
    exact Nat.add_le_add_left (max_le_max' le_rfl (max_le_max' le_rfl (max_le_max' le_rfl
      (max_le_max' h1 (Nat.add_le_add_left (Nat.add_le_add_left (Nat.add_le_add_left h1 1) _) 1))))) 1
  have hls : lsPriceLen lI ≤ lsPriceLen Hspan := by
    unfold lsPriceLen
    exact Nat.add_le_add (Nat.add_le_add_left hlc 1)
      (Nat.add_le_add_left (Nat.add_le_add_right (Nat.mul_le_mul_right _ (Nat.add_le_add_right hlI 1)) 0) _)
  have hli : txListItemPriceLen lI ≤ txListItemPriceLen Hspan := by
    unfold txListItemPriceLen
    exact Nat.add_le_add_right (Nat.add_le_add_left hri 1) _
  have hmul : lI * (bFixedIterContFast + 1) ≤ Hspan * (bFixedIterContFast + 1) :=
    Nat.mul_le_mul_right _ hlI
  unfold bAcLoopExitTight
  exact Nat.add_le_add (Nat.add_le_add_left hri 1)
    (Nat.add_le_add (Nat.add_le_add_left hls 1)
      (max_le_max' le_rfl
        (Nat.add_le_add_left
          (Nat.add_le_add (Nat.add_le_add_left hli 1)
            (Nat.add_le_add (Nat.add_le_add_left hls 1)
              (Nat.add_le_add_left
                (Nat.add_le_add_right (Nat.add_le_add_right (Nat.add_le_add_right hmul _) 1) 0) _))) _)))

private theorem acLoop_costR_len {a : Act σ} (ha : ActOK a guestCtx) (hcs : AcCS guestCtx a)
    {P N L0 C Ar : BitVec 64} {M1 : Mem} {I : Nat}
    (hIC : I < C.toNat) (hP : heapBase ≤ P.toNat) (hPN : P.toNat + N.toNat ≤ a.p0.hp)
    (hL0 : L0.toNat + 16 * C.toNat ≤ heapEnd)
    (hsin : SIn M1 L0 C.toNat P.toNat (P.toNat + N.toNat))
    (hsumN : sumLen M1 L0 C.toNat ≤ N.toNat)
    (hNspan : N.toNat ≤ Hspan)
    {s : State σ} (hD : DI a Ar (24 * C.toNat) (LV (kvA L0 C Ar I)) (MR L0 (16 * C.toNat) M1) s) :
    let lI := (rd M1 (L0 + BitVec.ofNat 64 (16 * I + 8))).toNat
    CostR (fun t => t = s) acLoop (acIterContLen lI) bAcLoopExitTight := by
  intro lI
  have hse := heapEnd_lt64
  have hI64 : I < 2 ^ 64 := by have := C.isLt; omega
  have hlI_le_sum : lI ≤ sumLen M1 L0 C.toNat := by
    have h1 : sumLen M1 L0 (I + 1) ≤ sumLen M1 L0 C.toNat := sumLen_mono M1 L0 (by omega)
    simp only [sumLen] at h1; omega
  have hlI_le_span : lI ≤ Hspan := by omega
  obtain ⟨hL, Γ, q, he, hh, hB, hn, hMR⟩ := hD
  have hlst : s.locals.lookup (nm "lst") = some (.rStruct [Wd L0, Wd C]) :=
    hL (nm "lst", .rStruct [Wd L0, Wd C]) (by simp [kvA])
  have hi : s.locals.lookup (nm "i") = some (Wd (BitVec.ofNat 64 I)) :=
    hL (nm "i", Wd (BitVec.ofNat 64 I)) (by simp [kvA])
  have hord := heap_ord hh
  have hqhp := hord.2.1
  have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
  have eI16 : BitVec.ofNat 64 I * BitVec.ofNat 64 16 = BitVec.ofNat 64 (16 * I) := by
    rw [mulN _ _ (by norm_num), ofNat_toNat_lt I hI64]
  have eAddrP : L0 + BitVec.ofNat 64 I * BitVec.ofNat 64 16 = L0 + BitVec.ofNat 64 (16 * I) := by rw [eI16]
  have eAddrL : L0 + (BitVec.ofNat 64 I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8) =
      L0 + BitVec.ofNat 64 (16 * I + 8) := by
    rw [eI16, BitVec.ofNat_add_ofNat]
  have hP_toNat : (L0 + BitVec.ofNat 64 (16 * I)).toNat = L0.toNat + 16 * I := tnl _ _ (by omega)
  have hL_toNat : (L0 + BitVec.ofNat 64 (16 * I + 8)).toNat = L0.toNat + (16 * I + 8) := tnl _ _ (by omega)
  have hrdP : rd s.memory (L0 + BitVec.ofNat 64 I * BitVec.ofNat 64 16) =
      rd M1 (L0 + BitVec.ofNat 64 (16 * I)) := by rw [eAddrP]; exact mr_rd hMR (by omega) (by omega)
  have hrdL : rd s.memory (L0 + (BitVec.ofNat 64 I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8)) =
      rd M1 (L0 + BitVec.ofNat 64 (16 * I + 8)) := by rw [eAddrL]; exact mr_rd hMR (by omega) (by omega)
  have hsinI := hsin I hIC
  refine costR_mono
    (Be := 1 + riPriceLen lI + (1 + lsPriceLen lI +
      max (1 + bTxfExit) (1 + bTxfNorm +
        (1 + txListItemPriceLen lI + (1 + lsPriceLen lI +
          (1 + 2 + (lI * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0)))))))
    ?_ le_rfl (ac_exit_mono hlI_le_span)
  unfold acLoop acG acIterContLen
  -- 1. `it = rlp_item(slotP, slotL)`
  refine costR_decCallP (ri_callee_len lI) ?_
    ((summ_funSpec hcs.item).and (freshFoot_rlp_item' guestCtx_code)) ?_
  · rintro _ _ rfl vs1 hvs1 _
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv' hvs1
    rw [ev_accP hlst hi hva, ev_accL hlst hi hvb, hrdP, hrdL]
    exact ⟨_, _, rfl, le_rfl⟩
  · intro s_in vs1 cal1 v1 st1 _ hs_in hvs1 hR12 hsh1
    subst s_in
    rcases hR12 with ⟨hR1, hFF1⟩
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv' hvs1
    have hva' := ev_accP hlst hi hva
    have hvb' := ev_accL hlst hi hvb
    subst hva'; subst hvb'
    rw [hrdP, hrdL] at hFF1
    obtain ⟨a0, b0, c0, d0, rfl⟩ := rstruct4_of_shape hsh1
    obtain ⟨Γ1, q1, he1, hh1, hmo1, hnf1, hnfp1, hmod1, -⟩ := heap_callM ha hh hR1
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [rlsSig]) rfl)
      (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    have hpe0 : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
    obtain ⟨q1', hq1', _, _, -, hQ1⟩ := hFF1 _ rfl q hpe0 hord trivial
    have hq1_eq : q1' = q1 := Option.some.inj (hq1'.symm.trans hh1.2.1)
    subst q1'
    obtain ⟨P', L', hvs', hRi⟩ := hQ1
    simp only [List.cons.injEq, Wd, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
    obtain ⟨rfl, rfl⟩ := hvs'
    obtain ⟨hc0_le, hbc0_in⟩ := hRi a0 b0 c0 d0 rfl
    obtain ⟨hb0_ge, hbc0_le⟩ := hbc0_in (by omega)
    have hq1_ge : q.hp ≤ q1.hp := hmo1.1
    -- Guard `it.0 != 1`
    refine costR_seq_guard ?_
    have hit1 : (setVarHOLFinite (nm "it") (.rStruct [Wd a0, Wd b0, Wd c0, Wd d0])
        { st1 with locals := s.locals }).locals.lookup (nm "it") = some (.rStruct [Wd a0, Wd b0, Wd c0, Wd d0]) :=
      lk_set_self _ _ _
    have hh1' : Heap a Γ1 q1 (setVarHOLFinite (nm "it") (.rStruct [Wd a0, Wd b0, Wd c0, Wd d0])
        { st1 with locals := s.locals }) := heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1
    exact costR_pre (acEnt_costR ha hcs hlI_le_span (by omega) (by omega) hc0_le hit1 hh1')
      (fun _ _ h => h.1)

private theorem ac_step_le (lI : Nat) (hl : 1 ≤ lI) :
    acIterContLen lI + 1 ≤ acPerByte * lI := by
  have hbase : acIterContLen 1 + 1 ≤ acPerByte * 1 := by decide
  have hslope : 4 * (Rlp.LcFast.rviW + 1 + 1) + 2 * (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) +
      (bFixedIterContFast + 1) ≤ acPerByte := by decide
  have hri := ri_lin (lI - 1)
  have hls := ls_lin (lI - 1)
  rw [Nat.add_sub_of_le hl] at hri hls
  have hfix : lI * (bFixedIterContFast + 1) = 1 * (bFixedIterContFast + 1) + (bFixedIterContFast + 1) * (lI - 1) := by
    rw [Nat.mul_comm _ (lI - 1), ← Nat.add_mul, Nat.add_sub_of_le hl]
  have h2 := Nat.mul_le_mul_right (lI - 1) hslope
  rw [Nat.add_mul, Nat.add_mul, Nat.mul_assoc 4, Nat.mul_assoc 2] at h2
  have h3 : acPerByte * 1 + acPerByte * (lI - 1) = acPerByte * lI := by
    rw [← Nat.mul_add, Nat.add_sub_of_le hl]
  unfold acIterContLen txListItemPriceLen at hbase ⊢
  omega

theorem decode_access_list_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "decode_access_list") SlPreG bAccTight := by
  have hF := foldOK_guestR (σ := σ)
  have hX := hF.hX
  have htab := tab26_guestR (σ := σ)
  have hrls : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_list_to_slices") rlsSig [] := ctab% htab
  have hitem : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_item") rlsSig [] := ctab% htab
  have hfix : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_fixed_bytes") txfSig [] := ctab% htab
  have hlitem : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_list_item") rlsSig [] := ctab% htab
  have hmc : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "memcpy") Helpers.sigMemcpy [] := ctab% htab
  have halloc : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "alloc") allocSig [] :=
    csumm_of_summ (builtinTab_sound hX hF.hH hF.hAC _ _ (by simp [builtinTab]))
  have hAS : AllocSpec σ guestCtx (nm "alloc") .heap := allocSpec_alloc hX
  have hAllocCost : CalleeCost σ guestCtx (nm "alloc") 2 := cAlloc2
  have hse := heapEnd_lt64
  intro vs body callee rs hl s0 hs0 ⟨hloc, ⟨Γ0, hG0⟩, hSl⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_access_list (by decide) hl
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨P', N', hvs, hP, p0, hp0, hPN⟩ := hSl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hArgs0 : ArgsOK Types.guestC Γ0 p0 acSig.params [Wd P, Wd N] :=
    argsOK_any (by simp [acSig]) rfl
  obtain ⟨ha, hh0⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS (WaveHelpers.capsOK_nil Types.guestC acSig)
    hG0 hp0 hArgs0 (fun c hc => by cases hc)
  set a := actOf Types.guestC Hooks.guestHooksR acSig [] [Wd P, Wd N] s0 Γ0 p0 with hadef
  have hcs : AcCS guestCtx a := ⟨hX, hrls, hitem, hfix, hlitem, halloc, hAS, hmc⟩
  have hord0 := heap_ord hh0
  have hNspan : N.toNat ≤ Hspan := by have := hord0.2.1; unfold Hspan; omega
  have hPs0 : s0.locals.lookup (nm "p") = some (Wd P) := by rw [hloc]; exact hlA
  have hNs0 : s0.locals.lookup (nm "len") = some (Wd N) := by rw [hloc]; exact hlB
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) acBody bAccTight from H s0 hs0 rfl hg0
  unfold acBody bAccTight
  -- Step 1: `lst = rlp_list_to_slices(p, len)`
  refine Band.costP_decCall (ls_callee_len Hspan le_rfl) ?_
    ((summ_funSpec hrls).and (freshFoot_rlp_list_to_slices_tile guestCtx_code)) ?_
  · intro s _ hs vs1 hvs1 _
    subst s
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    exact ⟨P, N, rfl, hP, p0, hp0, hord0, hPN, hNspan⟩
  · intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hR1, hFF1⟩ _ hsh1
    subst s
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    obtain ⟨L0, C, rfl⟩ := rstruct_of_shape hsh1
    obtain ⟨Γ1, q1, he1, hh1, hmo1, hnf1, hnfp1, hmod1, -⟩ := heap_callM ha hh0 hR1
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [rlsSig]) rfl)
      (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal1) = some p0 := hh0.2.1
    obtain ⟨p1, hp1, _, _, -, hQ1⟩ := hFF1 _ rfl p0 hpe0 hord0 ⟨P, N, rfl, hP, p0, hpe0, hPN⟩
    have hp1q1 : p1 = q1 := Option.some.inj (hp1.symm.trans hh1.2.1)
    subst p1
    obtain ⟨hL0_ge, hL0_hi, hrest1⟩ := hQ1 L0 C rfl
    obtain ⟨hsin1, hCN, hsumN, hge1⟩ := hrest1 P N rfl
    have hFz1 : FzB L0.toNat (16 * C.toNat) Γ1 q1 :=
      fzB_arr hh0 hh1 (hnfp1 rfl) (fun hn => hL0_ge (by omega)) hL0_hi
    have hL0_end : L0.toNat + 16 * C.toNat ≤ heapEnd := by have := (heap_ord hh1).2.1; omega
    have hC24 : (C * BitVec.ofNat 64 24).toNat = 24 * C.toNat := by
      rw [mulN _ _ (by norm_num), ofNat_toNat_lt _ (by unfold Hspan heapEnd heapBase at hNspan; omega)]
    -- Step 2: `recs = alloc(lst.1 * 24)`
    unfold acAlloc
    refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAllocCost)
      (fun _ _ _ _ _ _ => trivial) ((summ_funSpec halloc).and hAS) ?_
    intro s1 _ hs1 vs2 hvs2 cal2 v2 st2 ⟨hR2, hAS2⟩ _ hsh2
    subst hs1
    have hlst1 : (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }).locals.lookup
        (nm "lst") = some (.rStruct [Wd L0, Wd C]) := lk_set_self _ _ _
    change evs (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }) _ = some vs2 at hvs2
    rw [evs_cons (ev_mul2 (ev_bhCnt hlst1) (ev_cw _ 24)) evs_nil] at hvs2; cases hvs2
    set M1 := st1.memory
    obtain ⟨Ar, rfl⟩ := val_of_shapeEq_one' hsh2
    have hh1' : Heap a Γ1 q1 (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }) :=
      heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1
    obtain ⟨Γ2, q2, he2, hh2, ho2⟩ := alloc_out ha hh1' hR2 hAS2
    have hBlk2 : BlkF Ar (24 * C.toNat) Γ2 q2 := by have := ho2.blk; rwa [hC24] at this
    have hFr0 : ∀ z : BitVec 64, Overlap Ar.toNat (24 * C.toNat) z → ¬ a.p0.Allocated z.toNat := by
      have := ho2.fresh0; simp only [hC24] at this; exact this
    have hAr_end : Ar.toNat + 24 * C.toNat ≤ heapEnd := by have := ho2.stat.2.1; rwa [hC24] at this
    have hdj : ∀ x : BitVec 64, Overlap Ar.toNat (24 * C.toNat) x →
        ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * C.toNat) :=
      fun x hx ⟨h1, h2⟩ => ho2.fresh x (by rw [hC24]; exact hx) (hFz1 x h1 h2).2
    have hMR2 : MR L0 (16 * C.toNat) M1 Γ2 q2 st2.memory st2.globals :=
      ⟨fzB_after (heap_ord hh1') (heap_ord hh2) ho2.co.mono ho2.co.nf hFz1,
        fun y _ _ => congrFun ho2.mem y⟩
    -- Step 3: `i = 0; while i <+ lst.1 { acLoop }; return <recs, lst.1>`
    unfold acRest
    refine Inv.costP_dec fun s2 _ hs2 vi hvi _ => ?_
    subst hs2; rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    unfold acWhile
    let InvW : State σ → Prop := fun u =>
      ∃ I : Nat, I ≤ C.toNat ∧
        DI a Ar (24 * C.toNat) (LV (kvA L0 C Ar I)) (MR L0 (16 * C.toNat) M1) u
    refine (costP_while_weighted_split (I := InvW) (acPhi M1 L0 C) (acPerByte * Hspan) bAcLoopExitTight
      (noBrkB_sound acLoop (by decide)) ?_ ?_ ?_ ?_).pre ?_
    · intro u ⟨I, hIC, hL, Γ, q, he, hh, hB, hn, hMR⟩
      exact ⟨I, hIC, hL, Γ, q, he, heap_congr (s := u) ha.hH rfl rfl rfl rfl hh, hB, hn, hMR⟩
    · intro u; rfl
    · intro u ⟨I, hIC, hL, _⟩
      have hi := hL (nm "i", Wd (BitVec.ofNat 64 I)) (by simp [kvA])
      have hI64 : I < 2 ^ 64 := by have := C.isLt; omega
      simp only [acPhi, hi, Wd, ofNat_toNat_lt I hI64]
      exact Nat.mul_le_mul_left acPerByte (by omega)
    · intro u hu ⟨I, hIC, hD⟩ hc
      have hL := hD.1
      have hI64 : I < 2 ^ 64 := by have := C.isLt; omega
      have hlt : I < C.toNat := by
        have h1 := lower_true (cmp_true (ev_lw (hL (nm "i", Wd (BitVec.ofNat 64 I)) (by simp [kvA])))
          (ev_bhCnt (hL (nm "lst", .rStruct [Wd L0, Wd C]) (by simp [kvA]))) hc)
        rwa [ofNat_toNat_lt I hI64] at h1
      let lI := (rd M1 (L0 + BitVec.ofNat 64 (16 * I + 8))).toNat
      refine ⟨acIterContLen lI,
        acLoop_costR_len ha hcs hlt hP hPN hL0_end hsin1 hsumN hNspan hD, ?_⟩
      intro t ht ht_eq hg_t hcont
      subst t
      have hq := ac_loop_MR ha hcs hlt hAr_end hdj u hu hD (by rcases hcont with h | h <;> rw [h] <;> simp [Good])
      have hrn : (evaluateHOLFiniteState u acLoop).1 = none := by
        rcases hcont with h | h
        · exact h
        · exfalso
          have hab := (hq.2 .continue h).1
          rcases hab with ⟨_, _, heq⟩ | ⟨_, heq⟩ <;> cases heq
      have hD' := hq.1 hrn
      have hI1_64 : I + 1 < 2 ^ 64 := by have := C.isLt; omega
      refine ⟨⟨I + 1, by omega, hD'⟩, ?_⟩
      have hiu : u.locals.lookup (nm "i") = some (Wd (BitVec.ofNat 64 I)) :=
        hL (nm "i", Wd (BitVec.ofNat 64 I)) (by simp [kvA])
      have hit : (evaluateHOLFiniteState u acLoop).2.locals.lookup (nm "i") = some (Wd (BitVec.ofNat 64 (I + 1))) :=
        hD'.1 (nm "i", Wd (BitVec.ofNat 64 (I + 1))) (by simp [kvA])
      simp only [acPhi, hiu, hit, Wd, ofNat_toNat_lt I hI64, ofNat_toNat_lt (I + 1) hI1_64]
      have hsum_step : sumLen M1 L0 (I + 1) = sumLen M1 L0 I + lI := rfl
      have hsum_le : sumLen M1 L0 (I + 1) ≤ sumLen M1 L0 C.toNat := sumLen_mono M1 L0 (by omega)
      have hlI_pos : 1 ≤ lI := hge1 I hlt
      have hstep := ac_step_le lI hlI_pos
      have hmul : acPerByte * (sumLen M1 L0 C.toNat - (sumLen M1 L0 I + lI)) + acPerByte * lI =
          acPerByte * (sumLen M1 L0 C.toNat - sumLen M1 L0 I) := by
        rw [← Nat.mul_add]; congr 1; omega
      rw [hsum_step] at hsum_le ⊢
      omega
    · rintro t _ rfl
      refine ⟨0, Nat.zero_le _, ?_, Γ2, q2, ext_trans he1 he2,
        heap_congr (s := st2) ha.hH rfl rfl rfl rfl hh2, hBlk2, hFr0, hMR2⟩
      intro q hq
      simp only [kvA, List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl | rfl
      · dsimp only; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      · dsimp only; rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      · dsimp only; rw [lk_set_self]; rfl

#eval ("bAuthTight", bAuthTight)
#eval ("bAccTight", bAccTight)
#print axioms decode_authorizations_cost_tight
#print axioms decode_access_list_cost_tight

end InitECandidate.Solver.Tight2

