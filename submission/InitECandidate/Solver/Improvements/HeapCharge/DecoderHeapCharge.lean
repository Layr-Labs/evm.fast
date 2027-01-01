import InitECandidate.Solver.Improvements.HeapCharge.HeapRankedLoop

/-!
# Heap growth of a successfully decoded transaction

Specialize the `MemSafe.Rec.TxRec*` and `TxDec` proofs for a fresh return.
The 400-byte record is still live on return, with its base at or above
the entry heap pointer. The argument only charges successful decodes.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Rec
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.WaveHelpers
open InitECandidate.Solver.MemSafe.MptH InitECandidate.Solver.MemSafe.Dn
open InitECandidate.Solver.Spec.Mpt.Dec (SlPre FreshFoot SIn)
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type} {X : Ctx 64}

theorem txr_retGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar A cnt Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt s : Nat) (b27 b35 : Bool)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (BLs Ar A tt s) (ET2 a Ar A cnt Pt Nt b27 b35)) (.return (lv (nm "tx")))
      (NQM a Rv) := by
  have hMono : HooksMono a.C a.H := by rw [hcs.hCC, hcs.hH]; exact Hooks.guestHooksR_mono
  refine hoareG_return fun t hs' ⟨hL, Γ, q, he, hh, hB, hn, hE⟩ v hv => ?_
  rw [ev_lw (bl_tx hL)] at hv
  cases hv
  refine ⟨by simp, fun r' hr' hna => ?_⟩
  cases hr'
  have hreg : (a.C.ty Types.tTX).region = .heap := by rw [hcs.hCC]; exact Hooks.tx_heap
  have hprot : ∀ k, (a.C.ty Types.tTX).slot k = .prot := by rw [hcs.hCC]; exact Hooks.tx_prot
  have hnt : a.C.tags.lookup Types.tTX = none := by
    rw [hcs.hCC]; exact Types.recIds_untagged Types.tTX (by simp)
  have hmin : (a.C.ty Types.tTX).minSz ≤ 400 := by
    rw [hcs.hCC]; exact Types.recIds_minSz.1
  obtain ⟨⟨hT, -, -⟩, hEA⟩ := hE
  obtain ⟨hExt, hh2⟩ := Rec.heap_adopt ha hMono he hh (Ar := Ar) (n := 400) (ty := Types.tTX)
    hreg hprot hnt (by norm_num) (by norm_num) hmin ⟨hAb, hAr.2⟩ hAr.1 hB hn hgr
    (fun hLn => by
      rw [hcs.hH]
      exact Hooks.wf_of_txW rfl (List.mem_append_right _ (List.mem_singleton_self _))
        (Hooks.gamOK_of_layout (by rw [hcs.hCC] at hLn; exact hLn))
        (txw_of_tf hAr (Struct.ext_snoc Γ _) hT))
  refine ⟨_, q, hExt, heap_congr (s := t) ha.hH rfl rfl rfl rfl hh2, fun v' hv' => ?_⟩
  cases hv'
  have hBase : a.p0.hp ≤ Ar.toNat := by
    by_contra! hbad
    exact hn Ar ⟨hAr.1, by omega, by omega⟩ (Or.inl ⟨hAb, hbad⟩)
  exact hRv _ _ _ _ hBase ⟨_, List.mem_append_right _ (List.mem_singleton_self _), rfl, rfl, rfl⟩ hEA.2.2.2.2.2.2


/-- stage 10 -> end -/
theorem txr_finGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar A cnt Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt : Nat) {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (BLs Ar A tt 10) (ET2 a Ar A cnt Pt Nt false false)) txrFin (NQM a Rv) := by
  unfold txrFin
  have hU : ∀ args : List (ExpHOL 64), args.length = 3 → ∀ s,
      HoareG σ X (DI a Ar 400 (BLs Ar A tt s) (ET2 a Ar A cnt Pt Nt false false)) (txrU args)
        (DQ a Ar 400 (BLs Ar A tt s) (ET2 a Ar A cnt Pt Nt false false)) :=
    fun args hl s => txr_cv ha hAr (et2_call hcs.hCb false false) hcs.u256 (by simp [txfSig])
      (by simp [txfSig, hl]) (by simp [txfSig]) (by simp [txfSig])
  have hSt : ∀ f, f + 4 ≤ 50 → (∀ g ∈ txFacts, g < f ∨ f + 4 ≤ g) → ∀ s,
      HoareG σ X (DI a Ar 400 (BLs Ar A tt s) (ET2 a Ar A cnt Pt Nt false false)) (txrSt (8 * f) (lv (nm "v")))
        (DQ a Ar 400 (BLs Ar A tt s) (ET2 a Ar A cnt Pt Nt false false)) :=
    fun f h1 h2 s => txr_stv ha hAr (et2_store a false false) f h1 h2
  exact hoareG_seqDIM (hU _ rfl 10) (hoareG_seqDIM (hSt 36 (by norm_num) (by decide) 10)
    (hoareG_seqDIM (hU _ rfl 10) (hoareG_seqDIM (hSt 40 (by norm_num) (by decide) 10)
      (hoareG_seqDIM (hU _ rfl 10) (hoareG_seqDIM (hSt 44 (by norm_num) (by decide) 10)
        (txr_retGrowing ha hcs hgr hAr hAb tt 10 false false hRv))))))

theorem txr_tailGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar A cnt Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (BLs Ar A tt 7) (ET2 a Ar A cnt Pt Nt true true))
      (.seq txrAcc (.seq txrBlob (.seq txrAuth txrFin))) (NQM a Rv) :=
  hoareG_seqDIM (txr_acc ha hcs hgr hAr tt htt hcnt)
    (hoareG_seqDIM (txr_blob ha hcs hgr hAr tt htt hcnt)
      (hoareG_seqDIM (txr_auth ha hcs hgr hAr tt htt hcnt) (txr_finGrowing ha hcs hgr hAr hAb tt hRv)))

/-- from stage 1 (after the chain id; `v` declared) to the end -/
theorem txr_nonceGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar A cnt Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (BLs Ar A tt 1) (ET2 a Ar A cnt Pt Nt true true)) txrNonce (NQM a Rv) := by
  have hS := et2_store a (Ar := Ar) (A := A) (cnt := cnt) (Pt := Pt) (Nt := Nt) true true
  have hC := et2_call (Ar := Ar) (A := A) (cnt := cnt) (Pt := Pt) (Nt := Nt) hcs.hCb true true
  unfold txrNonce txrMid
  refine hoareG_seqDIM (txr_nonce_ite ha hcs hAr hS hC tt htt 1) (hoareG_seqDIM
    (txr_stv ha hAr hS 2 (by norm_num) (by decide)) (hoareG_seqDIM (txr_kinc_s ha tt 1 2 1 (by simp [txrKst]))
    (hoareG_seqDIM (txr_price ha hcs hAr hS hC tt htt) ?_)))
  refine hoareG_seqDIM (txr_cw ha hAr hC hcs.word (by simp [txwSig]) (by simp [txwSig])
    (by simp [txwSig]) (by simp [txwSig])) (hoareG_seqDIM (txr_stw ha hAr hS 18 (by norm_num) (by decide))
    (hoareG_seqDIM (txr_kinc_s ha tt 3 4 1 (by simp [txrKst]))
    (hoareG_seqDIM (txr_toC ha hcs hAr tt htt hcnt) (hoareG_seqDIM (hoareG_dqL (txr_stTO ha hAr) (fun m hm => hm.1))
    (hoareG_seqDIM (txr_kinc_s ha tt 4 5 1 (by simp [txrKst]))
    (hoareG_seqDIM (txr_cv ha hAr hC hcs.u256 (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig]))
    (hoareG_seqDIM (txr_stv ha hAr hS 20 (by norm_num) (by decide))
    (hoareG_seqDIM (txr_kinc_s ha tt 5 6 1 (by simp [txrKst]))
      (txr_data ha hcs hAr tt htt hcnt (txr_tailGrowing ha hcs hgr hAr hAb tt htt hcnt hRv))))))))))

theorem txr_VGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar A cnt Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (txrLB Ar A tt) (ET2 a Ar A cnt Pt Nt true true)) txrV (NQM a Rv) := by
  unfold txrV
  refine hoareG_decDIM ha.hH (L' := fun m => txrLB Ar A tt m ∧ m.lookup (nm "k") = some (Wd (BitVec.ofNat 64 0))) ?_ ?_
  · intro s hs hL v hv
    rw [ev_cw] at hv
    cases hv
    refine ⟨?_, lk_set_self _ _ _⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "tx")]; exact hL (nm "tx", Wd Ar) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "arr")]; exact hL (nm "arr", Wd A) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "t")]; exact hL (nm "t", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "nfields")]; exact hL (nm "nfields", _) (by simp)
  refine hoareG_decDIM ha.hH (L' := BLws Ar A tt 0) ?_ ?_
  · intro s hs ⟨hL, hk⟩ v hv
    rw [ev_cw] at hv
    cases hv
    have e : txrKst 0 tt = 0 := by simp [txrKst]
    unfold BLws; rw [e]
    refine ⟨?_, BitVec.ofNat 64 0, lk_set_self _ _ _⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl | rfl
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "tx")]; exact hL (nm "tx", Wd Ar) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "arr")]; exact hL (nm "arr", Wd A) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "t")]; exact hL (nm "t", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "nfields")]; exact hL (nm "nfields", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "k")]; exact hk
  refine hoareG_seqDIM (txr_chain_w ha hcs hAr (et2_store a true true) (et2_call hcs.hCb true true) tt htt) ?_
  refine hoareG_decDIM ha.hH (L' := BLs Ar A tt 1) ?_ (txr_nonceGrowing ha hcs hgr hAr hAb tt htt hcnt hRv)
  intro s hs ⟨hL, W, hW⟩ v hv
  obtain ⟨vs, rfl, hvs⟩ := ev_rstruct_inv hv
  rw [evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil)))] at hvs
  cases hvs
  refine ⟨?_, ⟨W, ?_⟩, ⟨BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0,
    lk_set_self _ _ _⟩⟩
  · refine lv_set hL (bl_kv_ne ⟨by decide, by decide, by decide, by decide, by decide⟩) _
  · rw [lk_set_ne _ _ (by decide)]; exact hW

theorem txr_LstGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar Pt Nt : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (tt : Nat) (htt : tt ≤ 4)
    (hPN : heapBase ≤ Pt.toNat ∧ Pt.toNat + Nt.toNat ≤ a.p0.hp)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx Pt Nt mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (txrL1 Ar tt Pt Nt) (EZ Ar)) txrLst (NQM a Rv) := by
  have hse := heapEnd_lt64
  unfold txrLst
  have hps : ∀ pt ∈ rlsSig.params, pt = .any := by simp [rlsSig]
  refine hoareG_decCallDIM ha hcs.rls (freshFoot_rlp_list_to_slices_tile hcs.hC) hps (by simp [rlsSig])
    (by simp [rlsSig])
    (L' := fun v m => ∃ A c : BitVec 64, (txrL1 Ar tt Pt Nt m ∧ m.lookup (nm "lst") = some v) ∧
      v = .rStruct [Wd A, Wd c])
    (E' := fun v Γ q mem g => EZ Ar Γ q mem g ∧ ∀ A c : BitVec 64,
      v = .rStruct [Wd A, Wd c] → EAr a Ar A c Pt Nt Γ q mem) ?_ ?_ ?_ ?_
  · intro s' hs hL vs hvs
    rw [evs_len2 hvs]; simp [rlsSig]
  · intro s' st v hL hsh
    obtain ⟨x, y, rfl⟩ := rstruct_of_shape hsh
    exact ⟨x, y, ⟨txrL1_set (s := ({ st with locals := s'.locals } : State σ))
      ⟨by decide, by decide, by decide, by decide⟩ _ hL, lk_set_self _ _ _⟩, rfl⟩
  · intro s' st vs callee v Γ Γ' q q' hs hL hvs hLc he hh hB hn hE co hsh
    obtain ⟨x, y, rfl⟩ := rstruct_of_shape hsh
    obtain ⟨hl1, a', d', htop⟩ := hL
    rw [evs_cons (Spec.Mpt.Dec.ev_rfield_w htop rfl) (evs_cons (Spec.Mpt.Dec.ev_rfield_w htop rfl) evs_nil)] at hvs
    cases hvs
    have hpe : ptrsOf (callEntryStateHOLFinite s' callee) = some q := hh.2.1
    have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
    obtain ⟨p', hp', hord', hmo, -, hQ⟩ := hLc _ rfl q hpe (heap_ord hh)
      ⟨Pt, Nt, rfl, hPN.1, q, hpe, by omega⟩
    have hp'q : p' = q' := Option.some.inj (hp'.symm.trans co.heap.2.1)
    subst hp'q
    obtain ⟨h0, h1, hrest⟩ := hQ x y rfl
    obtain ⟨hsin, hcn, -, -⟩ := hrest Pt Nt rfl
    have hqo := (heap_ord co.heap).2.1
    have hEZ := ez_call hcs.hCb hAr rlsSig [Wd Pt, Wd Nt] Γ Γ' q p' s' st s'.globals st.globals
        (coa_of_co co _) (fun x hx => argCells_any hps hx) hB hE
    refine ⟨Γ', p', ext_trans he co.ext, co.heap,
      blkF_after (heap_ord hh) (heap_ord co.heap) co.mono co.nf hB, hEZ, ?_⟩
    · intro A c hv
      simp only [ValueHOL.rStruct.injEq, List.cons.injEq, Wd, ValueHOL.val.injEq,
        HolWordLab.word.injEq, and_true] at hv
      obtain ⟨rfl, rfl⟩ := hv
      refine ⟨fzB_arr co.heap0 co.heap (co.nfp rfl) (fun hn => h0 (by omega)) h1, hsin, hPN.1, hPN.2,
        by omega, ?_, Or.inl hEZ.2, fun j hj => ?_⟩
      swap
      · rw [hEZ.1.2.1 rfl] at hj
        exact absurd hj (by simp)
      intro z hz ⟨hz1, hz2⟩
      have hal := (hB z hz).2
      have hpos : 0 < y.toNat := by omega
      have hq := h0 hpos
      unfold Ptrs.Allocated at hal
      obtain ⟨hz8, hz3, hz4⟩ := hz
      have hord := heap_ord hh
      obtain ⟨o1, o2, o3, o4, o5, -, -, -⟩ := hord
      obtain ⟨hAr1, hAr2⟩ := hAr
      unfold heapBase heapEnd scratchEnd at *
      omega
  · intro v
    refine txrExL (fun A => txrExL (fun c => ?_))
    refine hoareG_exP (fun hv => ?_)
    subst hv
    have hnf : txrNfOf tt ≤ 14 := by interval_cases tt <;> simp [txrNfOf]
    refine hoareG_decDIM ha.hH (L' := fun m => ((txrL1 Ar tt Pt Nt m ∧
      m.lookup (nm "lst") = some (.rStruct [Wd A, Wd c])) ∧ m.lookup (nm "arr") = some (Wd A))) ?_ ?_
    · intro s hs hL v' hv'
      rw [Spec.Mpt.Dec.ev_rfield_w hL.2 rfl] at hv'
      cases hv'
      refine ⟨⟨txrL1_set (s := s) ⟨by decide, by decide, by decide, by decide⟩ _ hL.1, ?_⟩,
        lk_set_self _ _ _⟩
      rw [lk_set_ne _ _ (by decide : nm "arr" ≠ nm "lst")]; exact hL.2
    · refine hoareG_seqDIM (hoareG_guardDL ha.hH
        (L' := fun m => ((txrL1 Ar tt Pt Nt m ∧ m.lookup (nm "lst") = some (.rStruct [Wd A, Wd c])) ∧
          m.lookup (nm "arr") = some (Wd A)) ∧ c = BitVec.ofNat 64 (txrNfOf tt)) ?_) ?_
      · intro s hs hL hc
        obtain ⟨⟨⟨h1, a', d', htop⟩, hlst⟩, harr⟩ := hL
        have hnfl := h1 (nm "nfields", Wd (BitVec.ofNat 64 (txrNfOf tt))) (by simp)
        rw [ev_cmp (Spec.Mpt.Dec.ev_rfield_w hlst rfl) (ev_lw hnfl)] at hc
        have hc' : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notEqual c (BitVec.ofNat 64 (txrNfOf tt)) = false := by
          by_contra hne
          have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notEqual c (BitVec.ofNat 64 (txrNfOf tt)) = true := by
            simpa using hne
          rw [if_pos this] at hc
          simp at hc
        exact ⟨⟨⟨⟨h1, a', d', htop⟩, hlst⟩, harr⟩, ne_false hc'⟩
      · refine hoareG_exP (fun hceq => ?_)
        have hcnt : c.toNat = txrNfOf tt := by
          rw [hceq, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
        refine txrDiE (E2 := ET2 a Ar A c Pt Nt true true) (fun Γ q mem g ⟨hz, hE⟩ => ⟨hz.1, hE A c rfl⟩)
          (hoareG_diL (txr_VGrowing ha hcs hgr hAr hAb tt htt hcnt hRv (A := A) (Pt := Pt) (Nt := Nt)) ?_)
        rintro m ⟨⟨⟨h1, -⟩, -⟩, harr⟩
        intro q hq
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
        rcases hq with rfl | rfl | rfl | rfl
        · exact h1 (nm "tx", Wd Ar) (by simp)
        · exact harr
        · exact h1 (nm "t", Wd (BitVec.ofNat 64 tt)) (by simp)
        · exact h1 (nm "nfields", Wd (BitVec.ofNat 64 (txrNfOf tt))) (by simp)

theorem txr_FBGrowing {a : Act σ} (ha : ActOK a X) (hcs : TxCS X a) (hgr : a.sg.grows = true)
    {Ar P N B0 : BitVec 64} (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hAb : heapBase ≤ Ar.toNat) (hPN : heapBase ≤ P.toNat ∧ P.toNat + N.toNat ≤ a.p0.hp)
    (hN0 : N.toNat ≠ 0) {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ' p' mem (tx : BitVec 64), a.p0.hp ≤ tx.toNat →
      (∃ o ∈ Γ', o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400) → TxK tx P N mem → Rv Γ' p' mem (Wd tx)) :
    HoareG σ X (DI a Ar 400 (txrLp Ar P N B0) (EZ Ar)) txrFirst (NQM a Rv) := by
  unfold txrFirst
  refine hoareG_seqDIM (txr_FB1 ha hcs hAr hPN hN0) ?_
  refine txrExL (fun tt => txrExL (fun Pt => txrExL (fun Nt => ?_)))
  refine hoareG_exP (fun ⟨htt, hP1, hP2, hE1, hE2⟩ => ?_)
  refine hoareG_seqDIM (txr_stL2 ha (fun m hm => hm.1 (nm "tx", Wd Ar) (by simp)) hAr
    (ez_store (Ar := Ar)) 0 1 (by norm_num) (by norm_num) (by decide) ?_) ?_
  · intro s hs hL v hv
    unfold txrT at hv
    rw [ev_lw (hL.1 (nm "t", Wd (BitVec.ofNat 64 tt)) (by simp))] at hv
    cases hv; simp [flattenHOL]
  refine hoareG_seqDIM (hoareG_guardDI ha.hH) ?_
  exact txr_LstGrowing ha hcs hgr hAr hAb tt htt ⟨hP1, hP2⟩
    (fun Γ' p' mem tx hb ho hK => hRv Γ' p' mem tx hb ho (txk_widen hE1 hE2 hK))


def TxEntry (lo : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  SlPre vs s ∧ ∃ p, ptrsOf s = some p ∧ lo ≤ p.hp

def TxFresh (lo : Nat) (vs : List (ValueHOL 64)) (Γ : Gam) (m : Mem) (v : ValueHOL 64) : Prop :=
  TxRxIn vs Γ m v ∧ ∀ tx, v = Wd tx → lo ≤ tx.toNat ∧
    ∃ o ∈ Γ, o.base = tx ∧ o.ty = Types.tTX ∧ o.size = 400

set_option maxHeartbeats 0 in
theorem sumSpecA_decode_transaction_rlp_inGrowing {σ : Type} {X : Ctx 64} (lo : Nat)
    (hF : FoldOK σ X Types.guestC (Hooks.guestHooksR (σ := σ)))
    (htab : CTabSound σ X Types.guestC (Hooks.guestHooksR (σ := σ)) ShardsJL.tab26) :
    SumSpecA σ X Types.guestC Hooks.guestHooksR (nm "decode_transaction_rlp") txSig
      (fun vs s _ => TxEntry lo vs s) (fun _ _ _ _ => False)
      (fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) := by
  have hX := hF.hX
  have hword : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_scalar_word") txwSig [] :=
    ctab% htab
  have hu256 : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_scalar_u256") txfSig [] :=
    ctab% htab
  have hfixed : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_fixed_bytes") txfSig [] :=
    ctab% htab
  have htoit : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_to_item") rlsSig [] :=
    ctab% htab
  have hbitem : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_bytes_item") rlsSig [] :=
    ctab% htab
  have hlitem : CSumm σ X Types.guestC Hooks.guestHooksR (nm "tx_list_item") rlsSig [] :=
    ctab% htab
  have hrdf : CSumm σ X Types.guestC Hooks.guestHooksR (nm "rlp_decode_fully") rlsSig [] :=
    ctab% htab
  have hrls : CSumm σ X Types.guestC Hooks.guestHooksR (nm "rlp_list_to_slices") rlsSig [] :=
    ctab% htab
  have hmz : CSumm σ X Types.guestC Hooks.guestHooksR (nm "memzero") Helpers.sigMemzero [] :=
    ctab% htab
  have halloc : CSumm σ X Types.guestC Hooks.guestHooksR (nm "alloc") allocSig [] :=
    csumm_of_summ (builtinTab_sound hX hF.hH hF.hAC _ _ (by simp [builtinTab]))
  have hAS : AllocSpec σ X (nm "alloc") .heap := allocSpec_alloc hX
  have hacc := sumSpecA_decode_access_list hF htab
  have hbh := sumSpecA_decode_blob_hashes hF htab
  have hau := sumSpecA_decode_authorizations hF htab
  refine sumSpecA_of_heapQGm hF.hH hF.hC hF.hal hF.hAC hF.hNS ?_
  intro vs body callee rs hl s0 _ hloc Γ0 p0 hpre ha hh
  rw [hX] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_transaction_rlp
    (by decide) hl
  obtain ⟨Pv, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨Lv, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨⟨Pv', Lv', hvs, hP, p, hp, hPL⟩, q0, hq0, hlo⟩ := hpre
  have hq : q0 = p0 := Option.some.inj (hq0.symm.trans hh.2.1)
  subst q0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hp0 : p = p0 := Option.some.inj (hp.symm.trans hh.2.1)
  subst p
  have hret : (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).sg.ret = [] := rfl
  have hRet : ∀ Γ' p' (v : ValueHOL 64), RetOK Γ' (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).p0 p'
      (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).vs
      (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).sg.ret v := by
    intro Γ' p' v i r w hr _
    rw [hret] at hr
    simp at hr
  refine hoareG_conseq (P := DI (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0) 0 0
    (LV [(nm "p", Wd Pv), (nm "len", Wd Lv)]) (fun _ _ _ _ => True))
    (Q := NQM (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0)
      (fun Γ' p' mem v => RetOK Γ' (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).p0 p'
        (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).vs
        (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0).sg.ret v ∧ TxFresh lo [Wd Pv, Wd Lv] Γ' mem v)) ?_ ?_ ?_
  rotate_left
  · intro t _ ht
    subst ht
    refine ⟨?_, Γ0, p0, ext_refl _, hh, blkF_zero Γ0 p0, fun x hx => ?_, trivial⟩
    · intro q hq
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl <;> rw [hloc] <;> assumption
    · obtain ⟨-, h1, h2⟩ := hx
      simp at h2
  · intro r t _ _ h r' hr hna
    obtain ⟨Γ', p', he, hh', hv⟩ := h.2 r' hr hna
    exact ⟨Γ', p', he, hh', hv⟩
  · have hcs : TxCS X (actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0) :=
      ⟨hX, rfl, rfl, rfl, hword, hu256, hfixed, htoit, hbitem, hlitem, hrdf, hrls, hmz, halloc, hAS, hacc, hbh, hau⟩
    refine txr_entry ha hcs ⟨hP, hPL⟩ (fun Ar B0 h1 h2 h3 hn0 => ?_)
    refine txr_FBGrowing ha hcs rfl ⟨h1, h3⟩ h2 ⟨hP, hPL⟩ hn0 ?_
    intro Γ' p' mem tx hb hx hK
    have fresh : lo ≤ tx.toNat := hlo.trans hb
    have heq : ∀ u, Wd tx = Wd u → tx = u := fun u h => by
      simpa only [Wd, ValueHOL.val.injEq, HolWordLab.word.injEq] using h
    refine ⟨hRet Γ' p' _, ⟨?_, ?_⟩, ?_⟩
    · intro tx' he
      obtain rfl := heq tx' he
      obtain ⟨o, ho, hob, hot, _⟩ := hx
      exact ⟨o, ho, hob, hot⟩
    · intro P N tx' hvs he
      obtain rfl := heq tx' he
      simp only [List.cons.injEq, and_true] at hvs
      simp only [Wd, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
      obtain ⟨rfl, rfl⟩ := hvs
      exact hK
    · intro tx' he
      obtain rfl := heq tx' he
      exact ⟨fresh, hx⟩

/-- **`decode_transaction_rlp` at the challenge context**, with the envelope fact. -/
theorem sumSpecA_decode_transaction_rlp_in_guestRGrowing {σ : Type} (lo : Nat) :
    SumSpecA σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "decode_transaction_rlp") txSig
      (fun vs s _ => TxEntry lo vs s) (fun _ _ _ _ => False)
      (fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) :=
  sumSpecA_decode_transaction_rlp_inGrowing lo foldOK_guestR tab26_guestR
set_option maxHeartbeats 0 in
/-- **`decode_transaction`'s summary**, with the envelope fact. -/
theorem sumSpecA_decode_transactionGrowing {σ : Type} (lo : Nat) :
    SumSpecA σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "decode_transaction") txSig
      (fun vs s _ => TxEntry lo vs s) (fun _ _ _ _ => False)
      (fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) := by
  have hF := foldOK_guestR (σ := σ)
  have hX := hF.hX
  have hrlp := sumSpecA_decode_transaction_rlp_in_guestRGrowing (σ := σ) lo
  refine sumSpecA_of_heapQGm hF.hH hF.hC hF.hal hF.hAC hF.hNS ?_
  intro vs body callee rs hl s0 _ hloc Γ0 p0 hpre ha hh
  rw [hX] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_transaction (by decide) hl
  obtain ⟨Pv, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨Lv, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨⟨Pv', Lv', hvs, hP, p, hp, hPL⟩, q0, hq0, hlo⟩ := hpre
  have hq : q0 = p0 := Option.some.inj (hq0.symm.trans hh.2.1)
  subst q0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hp0 : p = p0 := Option.some.inj (hp.symm.trans hh.2.1)
  subst p
  set a := actOf Types.guestC Hooks.guestHooksR txSig [] [.val (.word Pv), .val (.word Lv)] s0 Γ0 p0 with hadef
  have hRet : ∀ (Γ' : Gam) (p' : Ptrs) (v : ValueHOL 64), RetOK Γ' a.p0 p' a.vs a.sg.ret v :=
    fun Γ' p' v i r w hr _ => by simp [a, actOf, txSig] at hr
  let Rv0 : Gam → Ptrs → Mem → ValueHOL 64 → Prop := fun Γ' p' mem v =>
    RetOK Γ' a.p0 p' a.vs a.sg.ret v ∧ TxFresh lo [Wd Pv, Wd Lv] Γ' mem v
  have hps : ∀ pt ∈ txSig.params, pt = .any := by simp [txSig]
  refine hoareG_conseq (P := DI a 0 0 (LV [(nm "p", Wd Pv), (nm "len", Wd Lv)]) (fun _ _ _ _ => True))
    (Q := NQM a Rv0) ?_ ?_ ?_
  rotate_left
  · intro t _ ht
    subst ht
    refine ⟨?_, Γ0, p0, ext_refl _, hh, blkF00, nob00, trivial⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl <;> rw [hloc] <;> assumption
  · intro r t _ _ h r' hr hna
    obtain ⟨Γ', p', he, hh', hv⟩ := h.2 r' hr hna
    exact ⟨Γ', p', he, hh', fun v hv' => hv v hv'⟩
  unfold txdBody
  refine hoareG_decDIM ha.hH (L' := LV [(nm "tx", Wd (BitVec.ofNat 64 0)), (nm "p", Wd Pv), (nm "len", Wd Lv)]) ?_ ?_
  · intro s hs hL v hv
    rw [ev_cw] at hv
    cases hv
    exact lv_cons hL (by txrne) _
  refine hoareG_decDIM ha.hH (L' := LV [(nm "rc", Wd (BitVec.ofNat 64 0)), (nm "tx", Wd (BitVec.ofNat 64 0)),
    (nm "p", Wd Pv), (nm "len", Wd Lv)]) ?_ ?_
  · intro s hs hL v hv
    rw [ev_cw] at hv
    cases hv
    exact lv_cons hL (by txrne) _
  have hev : ∀ s : State σ, LV [(nm "rc", Wd (BitVec.ofNat 64 0)), (nm "tx", Wd (BitVec.ofNat 64 0)),
      (nm "p", Wd Pv), (nm "len", Wd Lv)] s.locals →
      evs s [lv (nm "p"), lv (nm "len")] = some [Wd Pv, Wd Lv] := fun s hL =>
    evs_cons (ev_lw (hL (nm "p", Wd Pv) (by simp))) (evs_cons (ev_lw (hL (nm "len", Wd Lv) (by simp))) evs_nil)
  have hpre' : ∀ (s : State σ) (Γ : Gam) (q : Ptrs) (callee : HolFiniteMapExact MlS (ValueHOL 64)),
      Heap a Γ q s → TxEntry lo [Wd Pv, Wd Lv] (callEntryStateHOLFinite s callee) := fun s Γ q callee hh0 =>
    ⟨⟨Pv, Lv, rfl, hP, q, hh0.2.1, by
      have h1 := hh0.2.2.1.1
      have e : a.p0.hp = p0.hp := rfl
      omega⟩, q, hh0.2.1, hlo.trans hh0.2.2.1.1⟩
  refine hoareG_seq (R := fun r t => (r = none → ∃ V : ValueHOL 64, DI a 0 0 (fun m => m.lookup (nm "tx") = some V)
      (fun Γ q mem _ => TxFresh lo [Wd Pv, Wd Lv] Γ mem V) t) ∧ (r ≠ none → NQM a Rv0 r t)) ?_
    (fun r t _ hr _ h => h.2 hr) ?_
  · unfold txdTry
    refine hoareG_callH hrlp ?_ ?_ ?_
    · intro s hs hD vs hvs callee v st hR hst
      obtain ⟨hL, Γ, q, he, hh0, -, -, -⟩ := hD
      rw [hev s hL] at hvs
      cases hvs
      obtain ⟨Γ', q', he', hh', -, -, -, -, -, hQ⟩ := heap_callMPQ (Pre := fun vs s _ => TxEntry lo vs s)
        (Q := fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) (r := .returned v) (st := st) ha hh0 hR
        (by simp [Good]) (by simp [Abortive]) (argsOK_any hps rfl) hps (hpre' s Γ q callee hh0)
        (by simp [txSig]) (fun _ => rfl)
      refine ⟨fun h => absurd h (by simp), fun k x hk hval => ?_⟩
      simp only [Option.some.injEq, Prod.mk.injEq] at hk
      obtain ⟨rfl, rfl⟩ := hk
      refine ⟨fun _ => ⟨v, lk_set_self _ _ _, Γ', q', ext_trans he he',
        heap_congr (s := st) ha.hH (t := setKvarHOLFinite .local (nm "tx") v { st with locals := s.locals })
          rfl rfl rfl rfl hh', blkF00, nob00, hQ v rfl⟩, fun h => absurd rfl h⟩
    · intro s hs hD vs hvs callee v st hR hst
      obtain ⟨hL, Γ, q, he, hh0, -, -, -⟩ := hD
      rw [hev s hL] at hvs
      cases hvs
      obtain ⟨Γ', q', he', hh', -⟩ := heap_callMPQ (Pre := fun vs s _ => TxEntry lo vs s)
        (Q := fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) (r := .exception (nm "RlpErr") v) (st := st) ha hh0 hR
        (by simp [Good]) (by simp [Abortive]; decide) (argsOK_any hps rfl) hps (hpre' s Γ q callee hh0)
        (by simp [txSig]) (fun _ => rfl)
      refine hoareG_raise fun t _ ht w _ => ?_
      subst ht
      refine ⟨fun h => absurd h (by simp), fun _ => ⟨by simp, fun r' hr' hna => ?_⟩⟩
      cases hr'
      exact ⟨Γ', q', ext_trans he he', heap_congr (s := st) ha.hH rfl rfl rfl rfl hh',
        fun v' hv' => by cases hv'⟩
    · intro s hs hD vs hvs callee r st hR hst habn hne
      obtain ⟨hL, Γ, q, he, hh0, -, -, -⟩ := hD
      rw [hev s hL] at hvs
      cases hvs
      refine ⟨fun h => absurd h (by simp), fun _ => ⟨by simp, fun r' hr' hna => ?_⟩⟩
      cases hr'
      obtain ⟨Γ', q', he', hh', -⟩ := heap_callMPQ (Pre := fun vs s _ => TxEntry lo vs s)
        (Q := fun vs _ _ r t Γ' => ∀ v, r = .returned v → TxFresh lo vs Γ' t.memory v) (r := r) (st := st) ha hh0 hR
        (abn_good' habn) hna (argsOK_any hps rfl) hps (hpre' s Γ q callee hh0) (by simp [txSig]) (fun _ => rfl)
      refine ⟨Γ', q', ext_trans he he', heap_congr (s := st) ha.hH rfl rfl rfl rfl hh', fun v' hv' => ?_⟩
      subst hv'
      rcases habn with ⟨e, x, h⟩ | ⟨e, h⟩ <;> cases h
  · refine hoareG_pre (P := fun s => ∃ V : ValueHOL 64, DI a 0 0 (fun m => m.lookup (nm "tx") = some V)
      (fun Γ q mem _ => TxFresh lo [Wd Pv, Wd Lv] Γ mem V) s) ?_ (fun s _ h => h.1 rfl)
    intro s hs ⟨V, hD⟩ hg
    refine hoareG_retDIM (Ar := 0) (n := 0) (L := fun m => m.lookup (nm "tx") = some V)
      (E := fun Γ q mem _ => TxFresh lo [Wd Pv, Wd Lv] Γ mem V) ha.hH ?_ s hs hD hg
    intro s' _ hL Γ q _ _ _ _ hE v hv
    have e : ev s' (lv (nm "tx")) = some V := hL
    rw [e] at hv
    cases hv
    exact ⟨hRet Γ q _, hE⟩

end InitECandidate.Solver.MemSafe.Rec

namespace DecoderHeapCharge
open HeapRankedLoop
open InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}

open InitECandidate.Solver.Spec.Mpt.Dec (SlPre) in
theorem cr_decodeGrowing (lo : Nat) : CallR (σ := σ) (nm "decode_transaction")
    (fun vs s Γ p => ArgsOK guestC Γ p Rec.txSig.params vs ∧ Rec.TxEntry lo vs s)
    (fun _ _ _ _ => False)
    (fun vs _ Γ p v t Γ' p' => RetOK Γ' p p' vs Rec.txSig.ret v ∧ (Rec.txSig.grows = false → NewFresh Γ Γ' p p) ∧
      Rec.TxFresh lo vs Γ' t.memory v) :=
  callR_mono_post (callR_of_sumSpecA (Pre := fun vs s _ => Rec.TxEntry lo vs s) (PW := fun _ _ _ _ => False)
    (Q := fun vs _ _ r t Γ' => ∀ v, r = .returned v → Rec.TxFresh lo vs Γ' t.memory v) (Rec.sumSpecA_decode_transactionGrowing lo)
    (by decide) (by intro g _ h; cases h) (fun _ _ _ _ _ h => h.elim))
    (fun _ _ _ _ v _ _ _ hq => ⟨hq.1, hq.2.1, hq.2.2 v rfl⟩)

section dd2
variable {E : EbE σ} {En : Env} {S : FS} {Z : List MlS} {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem hdec_charge (lo : Nat) (hQ : ResIns (nm "tx") QT) (hK : HypKeepG σ) (hE0 : ∀ o ∈ E.Γ0, KeepTy o.ty) (hS : SafeS S)
    (hT : Tidy Z S) (hz : ∀ g ∈ Z, ¬ (tabW.contains g = true))
    {pl0 ptxs0 ntx0 iv : BitVec 64} (hptxs : En (nm "ptxs") = some (.val (.word ptxs0)))
    (hi : En (nm "i") = some (.val (.word iv))) (hlt : iv.toNat < ntx0.toNat) (hbd : ntx0.toNat < 2 ^ 50)
    (hpl : S (Fct.obj pl0 tPL 136)) (h32 : S (Fct.pcv (pl0 + BitVec.ofNat 64 32) ptxs0))
    (h40 : S (Fct.pcv (pl0 + BitVec.ofNat 64 40) ntx0)) {k : ProgHOL 64}
    (hk : ∀ T : BitVec 64, Hoare σ guestCtx (fun s => PAX E (En.set (nm "tx") (.val (.word T)))
      (fun f => S f ∨ f = Fct.obj T tTX 0) (fun Γ p u => CPre Γ ∧ Rec.TxBuf Γ (Exb.gp0 p) u.memory T 152) s ∧ lo + 400 ≤ frontier s) k QT) :
    Hoare σ guestCtx (fun s => PA E En S s ∧ lo ≤ frontier s) (.decCall (nm "tx") .one (nm "decode_transaction") [txArg1, txArg2] k) QT := by
  refine hdecCallK hQ (FunSpec.and (cr_decodeGrowing lo) (gwk_tab (σ := σ) (by decide))) ?_
  rintro s hs ⟨hpa, hlo⟩ vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  have hpa : PA E En S s := ⟨⟨Γ, p, hr, hL⟩, hlk⟩
  have hbd' : iv.toNat < 2 ^ 50 := by omega
  obtain ⟨hv1, hv2⟩ := txArg_vals hpa hptxs hi hbd'
  obtain ⟨v1, vs1, rfl, h1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, vs2, rfl, h2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  have e1 := hv1 _ h1
  have e2 := hv2 _ h2
  subst e1; subst e2
  obtain ⟨hsin, hsobj⟩ := slice_facts (ebRun_G hr) (by
    obtain ⟨o, ho, hob, hot, -⟩ := hL _ hpl; exact ⟨o, ho, hob, hot⟩) (rd_of_pcv hpa h32) (rd_of_pcv hpa h40) hlt
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := ebRun_G hr
  obtain rfl : p = q0 := (Option.some.inj (hq0.symm.trans (ebRun_ptrs hr))).symm
  obtain ⟨x, hx, htx, hxlo, hxhi⟩ := hsobj
  have hlive := (hL0.1 x hx).2.2.2.2
  have hreg : (guestC.ty x.ty).region = .heap := by rw [htx]; decide
  rw [hreg] at hlive
  have hpre : ArgsOK guestC Γ p Rec.txSig.params [.val (.word (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat)))),
      .val (.word (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat + 8))))] ∧
      Rec.TxEntry lo [.val (.word (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat)))),
      .val (.word (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat + 8))))] (callEntryStateHOLFinite s callee) :=
    ⟨argsOK_any (by simp [Rec.txSig]) (by simp [Rec.txSig]), ⟨_, _, rfl, hsin.2.1,
      p, (ptrsOf_congr rfl).trans (ebRun_ptrs hr), by unfold Region.Live at hlive; unfold Obj.hi at hxhi; unfold Obj.lo at hlive; omega⟩,
      p, (ptrsOf_congr rfl).trans (ebRun_ptrs hr), by simpa [frontier, ebRun_ptrs hr] using hlo⟩
  obtain ⟨Γ', p', hstp, hrun, hL', hq⟩ := call_step (E := E) (W := fun g => tabW.contains g = true)
    (Pre := fun vs s Γ p => ArgsOK guestC Γ p Rec.txSig.params vs ∧ Rec.TxEntry lo vs s)
    (D := fun _ _ _ _ => False)
    (Q := fun vs s Γ p v t Γ' p' => RetOK Γ' p p' vs Rec.txSig.ret v ∧ (Rec.txSig.grows = false → NewFresh Γ Γ' p p) ∧
      Rec.TxFresh lo vs Γ' t.memory v) hR
    (fun g hg => hgl v rfl g hg) hr hL hpre (by intro f hf a ha h; exact h) (tidy_gmiss hT hz).1 (tidy_gmiss hT hz).2
  obtain ⟨-, -, htxrx, hFresh⟩ := hq
  obtain ⟨T, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨oT, hoT, hobT, hotT⟩ := htxrx.1 T rfl
  have hTxIn := htxrx.2 _ _ T rfl rfl
  obtain ⟨hr2, hC⟩ := ebRun_keepG hK hE0 hrun
  obtain ⟨x', hx', hbx, htx', hsx⟩ := hstp.1.ext x hx
  have hL1 : Layout guestC p' Γ' := by
    obtain ⟨q1, hq1, -, hL1, -⟩ := hstp.1.hG'
    obtain rfl : q1 = p' := Option.some.inj (hq1.symm.trans hstp.1.hp')
    exact hL1
  have hord1 := ebRun_ord (ebRun_stp (ebRun_loc hr callee (s.clock - 1)) hstp)
  have hxlo' : x'.lo ≤ (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat))).toNat := by
    unfold Obj.lo; rw [hbx]; exact hxlo
  have hxhi' : (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat))).toNat +
      (rd s.memory (ptxs0 + BitVec.ofNat 64 (16 * iv.toNat + 8))).toNat ≤ x'.hi := by
    unfold Obj.hi; unfold Obj.hi at hxhi; rw [hbx]; omega
  have hx'k : x' ∈ keepG Γ' := mem_keepG.mpr ⟨hx', htx' ▸ htx ▸ (keepTy_block _ (by simp))⟩
  have hLk : Layout guestC p' (keepG Γ') :=
    layout_shrink hL1 (fun o ho => (mem_keepG.mp ho).1) (((layout_nodup hL1).filter _).filter _)
  have hbuf := Rec.txBuf_of_txIn (Exb.gp0_ord hord1) (layout_gp0 (fun o ho => (mem_keepG.mp ho).2.1) hLk) hx'k
    (htx' ▸ htx) hxlo' hxhi' hTxIn
  refine hoare_pre (hk T) ?_
  intro t _ ht
  subst ht
  refine ⟨?_, ?_⟩
  swap
  · have b : frontier (setVarHOLFinite (nm "tx") (.val (.word T)) { st with locals := s.locals }) = p'.hp := by
      change ((ptrsOf st).map Ptrs.hp).getD 0 = _
      simp [hstp.1.hp']
    obtain ⟨hbase, o, ho, hob, hot, hos⟩ := hFresh T rfl
    have hi := ((live_of hL1 ho).1 (by rw [hot]; decide)).2
    unfold Obj.hi at hi
    rw [hob, hos] at hi
    rw [b]
    omega
  have hH : HoldsAll E.p0 (keepG Γ') p' { st with locals := s.locals } (fun f => S f ∨ f = Fct.obj T tTX 0) := by
    intro f hf
    rcases hf with hf | rfl
    · exact holds_keepG (hS f hf) (hL' f hf)
    · exact ⟨oT, mem_keepG.mpr ⟨hoT, hotT ▸ keepTy_block _ (by simp [PlTys])⟩, hobT, hotT, Nat.zero_le _⟩
  refine ⟨⟨keepG Γ', p', ebRun_set hr2 _ _, ?_, hC, hbuf⟩, lke_set (lke_restore hlk) _ _⟩
  intro f hf
  have := (holdsAll_loc hH s.locals st.clock) f hf
  cases f <;> exact this

end dd2
#print axioms hdec_charge
end DecoderHeapCharge
