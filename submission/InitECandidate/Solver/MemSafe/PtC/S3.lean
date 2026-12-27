import InitECandidate.Solver.MemSafe.PtC.S2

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

theorem regularCallCost {dst : Option (VarKind × MlS)} {f : MlS} {args : List (ExpHOL 64)}
    (regular : f ≠ nm "encode_receipt" := by decide)
    (regular2 : f ≠ nm "recover_sender_with_chain_id" := by decide)
    (regular3 : f ≠ nm "encode_transaction" := by decide)
    (regular4 : f ≠ nm "check_transaction" := by decide)
    (regular4b : f ≠ nm "validate_transaction" := by decide)
    (regular5 : f ≠ nm "calculate_blob_gas_price" := by decide)
    (regular6 : f ≠ nm "increment_nonce" := by decide)
    (regular7 : f ≠ nm "set_account_balance" := by decide)
    (regular8 : f ≠ nm "create_ether" := by decide)
    (regular9 : f ≠ nm "get_account" := by decide)
    (regular10 : f ≠ nm "keccak256" := by decide)
    (regular11 : f ≠ nm "compute_contract_address" := by decide)
    (regular12 : f ≠ nm "udiv_small5" := by decide)
    (present : (Shards.finalState.1.lookup f).isSome = true := by decide +kernel) :
    CostLeaf (.call (some (dst, none)) f args) := by
  obtain ⟨bound, lookup⟩ := Option.isSome_iff_exists.mp present
  refine Or.inr ?_
  simp only [InitECandidate.Solver.Walk.costFinH23, costA, cbd, tbl, InitECandidate.Solver.Walk.tblH23, lookup,
    if_neg regular, if_neg regular2, if_neg regular3, if_neg regular4, if_neg regular4b, if_neg regular5,
    if_neg regular6, if_neg regular7, if_neg regular8, if_neg regular9,
    if_neg regular10, if_neg regular11, if_neg regular12, Option.map_some]
  cases InitECandidate.Solver.Walk.hFind23 f <;> rfl

theorem cpt_c3A {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    (hP : PtPre E) (hQT : LocIns QT) (C : Cx2 E En S rp rl buf n CV w)
    (hk : ∀ (En' : Env) (S' : FS) (a b c : BitVec 64) (pr : List (BitVec 64)), pr.length = 4 →
      AuthImplProp E →
      CxB E En' S' rp rl buf n CV w [(nm "price", wv pr), (nm "intrinsic", wv [a, b, c])]
        [Fct.prop (a.toNat ≤ 2 ^ 24)] → CW' (PA E En' S') ptS23 (cbd ptS23) QT) :
    CW' (PA E En S) ptS14 (cbd ptS14) QT := by
  unfold ptS14
  refine cw_dec_validate hP (locIns_resIns hQT _) C.1.tx ⟨w, C.2.1⟩ (fun g ty h => (C.1.gl g ty h).1) ?_
  intro a b c hAuth
  have C1 := cx2_prop C (x := nm "intrinsic") (by decide) (by decide) (wv [a, b, c]) (a.toNat ≤ 2 ^ 24)
  have hex1 := ex_cons (ex_nil En) (x := nm "intrinsic") (by simp) (wv [a, b, c])
  have hfx1 : FXs (fun f => S f ∨ f = Fct.prop (a.toNat ≤ 2 ^ 24)) [Fct.prop (a.toNat ≤ 2 ^ 24)] := by
    intro f hf; simp at hf; subst hf; exact Or.inr rfl
  unfold ptS15
  refine cw_seqN hn_skip ?_
  unfold ptS16
  refine cw_decF (locIns_resIns hQT _) (C1.1.un _ (by decide)) ?_
  unfold ptS17
  refine cw_decNoNF (locIns_resIns hQT _) tab_check_transaction
    (callOK_lvbufs csOK_tbl_sk ⟨by simp, by simp⟩ (by decide) (by intro g h; simp at h) check_fin rfl
      (by par_tac) (by
        intro i n' h
        rcases i with _ | _ | i <;> simp at h
        subst h
        exact ⟨nm "sender", w, rfl, C1.2.1, C1.2.2.2⟩)
      (fun g ty h => (C1.1.gl g ty h).1)) ?_
  intro v hsh
  obtain ⟨pr, hpr, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
  have C2 := cx2_set C1 (x := nm "price") (by decide) (by decide) (wv pr)
  have hex2 := ex_cons hex1 (x := nm "price") (by simp <;> decide) (wv pr)
  unfold ptS18
  refine cw_seqN hn_skip ?_
  unfold ptS19
  refine cw_decAnyU (locIns_resIns hQT _) tab_calculate_total_blob_gas (by simp) rfl blobtotal_fin rfl
    (fun g ty h => (C2.1.gl g ty h).1) (C2.1.un _ (by decide)) ?_
  unfold ptS20
  refine cw_decNoNFU (locIns_resIns hQT _) tab_get_account
    (callOK_lvbufs csOK_tbl ⟨by simp, by simp⟩ (by decide) (by intro g h; simp at h) getacct_fin rfl
      (by par_tac) (by
        intro i n' h
        rcases i with _ | i <;> simp at h
        subst h
        exact ⟨nm "sender", w, rfl, C2.2.1, C2.2.2.2⟩)
      (fun g ty h => (C2.1.gl g ty h).1)) (C2.1.un _ (by decide)) ?_
  unfold ptS21
  refine cw_seqN hn_skip ?_
  unfold ptS22
  refine cw_decF (locIns_resIns hQT _) (C2.1.un _ (by decide)) ?_
  exact hk _ _ a b c pr hpr hAuth ⟨C2, hex2, hfx1⟩

/-- Piece B: `ptS23` to `ptS28` (blob fee branch, `gas`, `egf`, `execution_gas`). -/

theorem cpt_c3B {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {a b c : BitVec 64} {pr : List (BitVec 64)} {fs : List Fct}
    (hQT : LocIns QT)
    (C : CxB E En S rp rl buf n CV w [(nm "price", wv pr), (nm "intrinsic", wv [a, b, c])] fs)
    (hk : ∀ (En' : Env) (S' : FS) (eg : BitVec 64),
      CxB E En' S' rp rl buf n CV w
        [(nm "execution_gas", .val (.word eg)), (nm "price", wv pr), (nm "intrinsic", wv [a, b, c])] fs →
      CW' (PA E En' S') ptS29 (cbd ptS29) QT) :
    CW' (PA E En S) ptS23 (cbd ptS23) QT := by
  obtain ⟨C2, hex2, hfx⟩ := C
  have guardCost : Cost σ guestCtx ptS25 (cbd ptS25) := by
    have blobPresent : (Shards.finalState.1.lookup (nm "calculate_blob_gas_price")).isSome = true := by
      decide +kernel
    have feePresent : (Shards.finalState.1.lookup (nm "fee_mul")).isSome = true := by
      decide +kernel
    obtain ⟨blobPrice, blobLookup⟩ := Option.isSome_iff_exists.mp blobPresent
    obtain ⟨feePrice, feeLookup⟩ := Option.isSome_iff_exists.mp feePresent
    have regularBlob : nm "calculate_blob_gas_price" ≠ nm "encode_receipt" := by decide
    have regularFee : nm "fee_mul" ≠ nm "encode_receipt" := by decide
    have regularBlob2 : nm "calculate_blob_gas_price" ≠ nm "recover_sender_with_chain_id" := by decide
    have regularFee2 : nm "fee_mul" ≠ nm "recover_sender_with_chain_id" := by decide
    have regularBlob3 : nm "calculate_blob_gas_price" ≠ nm "encode_transaction" := by decide
    have regularFee3 : nm "fee_mul" ≠ nm "encode_transaction" := by decide
    have regularBlob4 : nm "calculate_blob_gas_price" ≠ nm "check_transaction" := by decide
    have regularBlob4b : nm "calculate_blob_gas_price" ≠ nm "validate_transaction" := by decide
    have regularFee4 : nm "fee_mul" ≠ nm "check_transaction" := by decide
    have regularFee5 : nm "fee_mul" ≠ nm "calculate_blob_gas_price" := by decide
    have e : cbd ptS25 = max (1 + InitECandidate.Solver.Divm.BlobFast.bCalcBlobFast + (1 + tbl (nm "fee_mul") + 0)) 0 := by
      have h224 : cbd ptS224 = 0 := by decide_cbv
      have hb : tbl (nm "calculate_blob_gas_price") = InitECandidate.Solver.Divm.BlobFast.bCalcBlobFast := by
        simp only [tbl, blobLookup, if_neg regularBlob, if_neg regularBlob2, if_neg regularBlob3,
          if_neg regularBlob4, if_neg regularBlob4b, if_true]
      have hsk : cbd .skip = 0 := by decide_cbv
      simp only [ptS25, ptS222, ptS223, cbd, hb, h224] at hsk ⊢
      rw [show (Wg.costFin ProgHOL.skip).getD 0 = 0 from hsk]
    rw [e]
    unfold ptS25 ptS222 ptS223 ptS224
    exact cost_ite (cost_decCall InitECandidate.Solver.Divm.BlobFast.calc_blob_cost_fast
      (cost_decCall (calleeCost_tbl (σ := σ) feePresent)
        (cost_assign _ _ _))) cost_skip
  unfold ptS23
  refine cw_seqC (P1 := PA E En S) ⟨Inv.costP_of_cost guardCost, (?_ : HN (PA E En S) ptS25 (PA E En S))⟩ ?_
  · unfold ptS25
    refine hn_ite ?_ (hn_pre hn_skip (fun s _ h => h.1))
    refine hn_pre ?_ (fun s _ h => h.1)
    unfold ptS222
    refine hdecAnyU (QT := fun r t => r = none ∧ PA E En S t)
      (resIns_PA (C2.1.un _ (by decide))) tab_calculate_blob_gas_price (by simp) rfl blobprice_fin rfl
      (fun g ty h => (C2.1.gl g ty h).1) (C2.1.un _ (by decide)) ?_
    unfold ptS223
    refine hdecAnyU (resIns_PA (C2.1.un _ (by decide))) tab_fee_mul (by simp) rfl feemul_fin rfl
      (fun g ty h => (C2.1.gl g ty h).1) (C2.1.un _ (by decide)) ?_
    unfold ptS224
    exact hassignF (C2.1.un _ (by decide))
  unfold ptS24
  refine cw_decF (locIns_resIns hQT _) (C2.1.un _ (by decide)) ?_
  unfold ptS26
  refine cw_decAnyU (locIns_resIns hQT _) tab_fee_mul (by simp) rfl feemul_fin rfl
    (fun g ty h => (C2.1.gl g ty h).1) (C2.1.un _ (by decide)) ?_
  unfold ptS27
  refine cw_decF (locIns_resIns hQT _) (C2.1.un _ (by decide)) ?_
  unfold ptS28
  refine cw_decW (locIns_resIns hQT _) fun eg => ?_
  have C3 := cx2_set C2 (x := nm "execution_gas") (by decide) (by decide) (.val (.word eg))
  have hex3 := ex_cons hex2 (x := nm "execution_gas") (by simp <;> decide) (.val (.word eg))
  exact hk _ _ eg ⟨C3, hex3, hfx⟩

/-- Piece C: `ptS29` to `ptS31` (`regular_budget`, `mgas`, `reservoir`). -/

theorem cpt_c3C {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {a b c eg : BitVec 64} {pr : List (BitVec 64)}
    (hQT : LocIns QT)
    (C : CxB E En S rp rl buf n CV w
      [(nm "execution_gas", .val (.word eg)), (nm "price", wv pr), (nm "intrinsic", wv [a, b, c])]
      [Fct.prop (a.toNat ≤ 2 ^ 24)])
    (hk : ∀ (En' : Env) (S' : FS) (z rs : BitVec 64),
      CxB E En' S' rp rl buf n CV w
        [(nm "reservoir", .val (.word rs)), (nm "mgas", .val (.word z)),
          (nm "regular_budget", .val (.word (BitVec.ofNat 64 16777216 - a))),
          (nm "execution_gas", .val (.word eg)), (nm "price", wv pr), (nm "intrinsic", wv [a, b, c])]
        [Fct.prop (z.toNat ≤ 2 ^ 24)] → CW' (PA E En' S') ptS32 (cbd ptS32) QT) :
    CW' (PA E En S) ptS29 (cbd ptS29) QT := by
  obtain ⟨C3, hex3, hfx1⟩ := C
  unfold ptS29
  refine cw_decT (w := BitVec.ofNat 64 16777216 - a) (locIns_resIns hQT _) ?_ ?_
  · intro s hpa v hv
    have h1 := ex_get hex3 (x := nm "intrinsic") (v := wv [a, b, c]) (by simp)
    have := evI_sub (evI_cw s 16777216) (evI_rf (evI_lv (hpa.2 _ _ h1)) (i := 0) (by simp)) v hv
    simpa using this
  have C4 := cx2_set C3 (x := nm "regular_budget") (by decide) (by decide)
    (.val (.word (BitVec.ofNat 64 16777216 - a)))
  have hex4 := ex_cons hex3 (x := nm "regular_budget") (by simp <;> decide)
    (.val (.word (BitVec.ofNat 64 16777216 - a)))
  refine cw_ghost (P := (BitVec.ofNat 64 16777216 - a).toNat ≤ 2 ^ 24) (fun s hs => ?_) ?_
  · have ha : a.toNat ≤ 2 ^ 24 := pa_prop hs (hfx1 _ (List.mem_cons_self ..))
    rw [BitVec.toNat_sub]
    simp only [BitVec.toNat_ofNat]
    omega
  have C5 := cx2_addp C4 ((BitVec.ofNat 64 16777216 - a).toNat ≤ 2 ^ 24)
  have hfx5 := fxs_addp hfx1 ((BitVec.ofNat 64 16777216 - a).toNat ≤ 2 ^ 24)
  unfold ptS30
  refine cw_dec_min (rb := BitVec.ofNat 64 16777216 - a) (eg := eg) (locIns_resIns hQT _)
    (fun s hpa => evI_lv (hpa.2 _ _ (ex_get hex4 (x := nm "regular_budget") (by simp))))
    (fun s hpa => evI_lv (hpa.2 _ _ (ex_get hex4 (x := nm "execution_gas") (by simp))))
    (fun g ty h => (C5.1.gl g ty h).1) ?_
  intro z
  have C6 := cx2_prop C5 (x := nm "mgas") (by decide) (by decide) (.val (.word z))
    (z.toNat ≤ (BitVec.ofNat 64 16777216 - a).toNat)
  have hex6 := ex_cons hex4 (x := nm "mgas") (by simp <;> decide) (.val (.word z))
  have hfx6 := fxs_addp hfx5 (z.toNat ≤ (BitVec.ofNat 64 16777216 - a).toNat)
  refine cw_ghost (P := z.toNat ≤ 2 ^ 24) (fun s hs => ?_) ?_
  · have h1 := pa_prop hs (fxs_get hfx6 (f := Fct.prop (z.toNat ≤ (BitVec.ofNat 64 16777216 - a).toNat)) (List.mem_cons_self ..))
    have h2 := pa_prop hs (fxs_get hfx6 (f := Fct.prop ((BitVec.ofNat 64 16777216 - a).toNat ≤ 2 ^ 24)) (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
    omega
  have C7 := cx2_addp C6 (z.toNat ≤ 2 ^ 24)
  have hfx7 := fxs_addp hfx6 (z.toNat ≤ 2 ^ 24)
  unfold ptS31
  refine cw_decW (locIns_resIns hQT _) fun rs => ?_
  have C8 := cx2_set C7 (x := nm "reservoir") (by decide) (by decide) (.val (.word rs))
  have hex8 := ex_cons hex6 (x := nm "reservoir") (by simp <;> decide) (.val (.word rs))
  exact hk _ _ z rs ⟨C8, hex8, fun f hf => by rw [List.mem_singleton] at hf; subst hf; exact hfx7 _ (List.mem_cons_self ..)⟩

/-- Piece D: `ptS32` to `ptS37`. -/

theorem cpt_c3D {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64} {ex : List (MlS × ValueHOL 64)}
    {fs : List Fct} (hQT : LocIns QT) (C : CxB E En S rp rl buf n CV w ex fs)
    (hk : CxB E En S rp rl buf n CV w ex fs → CW' (PA E En S) ptS38 (cbd ptS38) QT) :
    CW' (PA E En S) ptS32 (cbd ptS32) QT := by
  have C8 := C.1
  unfold ptS32
  refine cw_seqC ⟨?_, hn_callC tab_increment_nonce
    (callOK_lvbufs csOK_tbl_jr_sk ⟨by decide, by decide⟩ (by decide) (by intro g hg; simpa using hg) incnonce_fin rfl
      (by par_tac) (by
        intro i n' h
        rcases i with _ | i <;> simp at h
        subst h
        exact ⟨nm "sender", w, rfl, C8.2.1, C8.2.2.2⟩)
      (fun g ty h => (C8.1.gl g ty h).1))⟩ ?_
  · rw [show cbd (callD (nm "increment_nonce") [lv (nm "sender")]) = 1 + InitECandidate.Solver.Dst.bIN + 0 by
      simp [callD, cbd, tbl_in]]
    refine Inv.costP_callD (InitECandidate.Solver.Dst.in_cost (σ := σ)) fun s _ hpa vs hvs callee => ?_
    obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
    rw [evs_cons (ev_lv_eq (hlk _ _ C8.2.1)) evs_nil] at hvs
    cases hvs
    have hre := ptRun_loc hr callee (s.clock - 1)
    have hG := ptRun_G hre
    have hp := ptRun_ptrs hre
    have hb : BufOK guestC Γ p w.toNat 20 := fun a ⟨h1, h2, h3⟩ => (hL _ C8.2.2.2).1 a ⟨h1, h2, by omega⟩
    exact ⟨Γ, p, hG, hp, Entry2.argsOK_sgB hb, Frames.reqOK_jrs Frames.incCaps_g hG (ptRun_jr hre)⟩
  unfold ptS33
  refine cw_decF (locIns_resIns hQT _) (C8.1.un _ (by decide)) ?_
  unfold ptS34
  refine cw_seqN (hc := regularCallCost (f := nm "u256_sub")) (hn_callAssign tab_u256_sub
    (callOK_any csOK_nil (by simp) rfl u256sub_fin (fun s _ vs hvs => by rw [evs_length hvs]; rfl)
      (fun g ty h => (C8.1.gl g ty h).1)) (C8.1.un _ (by decide))) ?_
  unfold ptS35
  refine cw_seqN (hc := regularCallCost (f := nm "u256_sub")) (hn_callAssign tab_u256_sub
    (callOK_any csOK_nil (by simp) rfl u256sub_fin (fun s _ vs hvs => by rw [evs_length hvs]; rfl)
      (fun g ty h => (C8.1.gl g ty h).1)) (C8.1.un _ (by decide))) ?_
  unfold ptS36
  refine cw_seqC ⟨?_, hn_callC tab_set_account_balance
    (callOK_lvbufs csOK_tbl_jr_sk ⟨by decide, by decide⟩ (by decide) (by intro g hg; simpa using hg) setbal_fin rfl
      (by par_tac) (by
        intro i n' h
        rcases i with _ | _ | i <;> simp at h
        subst h
        exact ⟨nm "sender", w, rfl, C8.2.1, C8.2.2.2⟩)
      (fun g ty h => (C8.1.gl g ty h).1))⟩ ?_
  · rw [show cbd (callD (nm "set_account_balance") [lv (nm "sender"), lv (nm "bal")]) =
        1 + InitECandidate.Solver.Dst.bSAB + 0 by simp [callD, cbd, tbl_sab]]
    refine Inv.costP_callD (InitECandidate.Solver.Dst.sab_cost (σ := σ)) fun s _ hpa vs hvs callee => ?_
    obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
    obtain ⟨v1, v2, rfl, h1, _⟩ := evs2 hvs
    have h1' : v1 = .val (.word w) := evI_lv (hlk _ _ C8.2.1) v1 h1
    subst h1'
    have hre := ptRun_loc hr callee (s.clock - 1)
    have hG := ptRun_G hre
    have hp := ptRun_ptrs hre
    have hb : BufOK guestC Γ p w.toNat 20 := fun a ⟨h1, h2, h3⟩ => (hL _ C8.2.2.2).1 a ⟨h1, h2, by omega⟩
    exact ⟨Γ, p, hG, hp, WaveHelpers.argsOK_2 ⟨w, rfl, hb⟩ trivial,
      Frames.reqOK_jrs Wg.csok_ce.gl hG (ptRun_jr hre)⟩
  unfold ptS37
  refine cw_seqN hn_skip ?_
  exact hk C

/-- **Chunk 3**: `ptS14` (validate_transaction) to `ptS38`. -/

theorem cpt_c3 {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    (hP : PtPre E) (hQT : LocIns QT) (C : Cx2 E En S rp rl buf n CV w)
    (hk : ∀ (En' : Env) (S' : FS) (a b c : BitVec 64) (pr : List (BitVec 64)) (mg rs : BitVec 64),
      AuthImplProp E →
      Cx3 E En' S' rp rl buf n CV w a b c pr mg rs → CW' (PA E En' S') ptS38 (cbd ptS38) QT) :
    CW' (PA E En S) ptS14 (cbd ptS14) QT :=
  cpt_c3A hP hQT C fun En1 S1 a b c pr hpr hAuth C1 =>
  cpt_c3B hQT C1 fun En2 S2 eg C2 =>
  cpt_c3C hQT C2 fun En3 S3 z rs C3 =>
  cpt_c3D hQT C3 fun C4 =>
  hk _ _ a b c pr z rs hAuth ⟨C4.1, ex_get C4.2.1 (by simp), ex_get C4.2.1 (by simp), hpr, ex_get C4.2.1 (by simp),
    ex_get C4.2.1 (by simp), C4.2.2 _ (List.mem_cons_self ..)⟩

end InitECandidate.Solver.MemSafe.PtC
