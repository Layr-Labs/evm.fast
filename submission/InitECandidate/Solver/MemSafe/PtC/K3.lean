import InitECandidate.Solver.MemSafe.PtC.K2

/-!
# PtC: the cost kit, part 3 (rules of the walk `PA` with costs)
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

theorem shEq_wv (ws : List (BitVec 64)) (sh : ShapeHOL) (h : shK ws.length = sh) :
    shapeEqHOL (shapeOfHOLExact (wv ws)) sh = true :=
  (shapeEqHOL_eq_true _ _).mpr (by rw [shapeOf_wv, h])

theorem sz_comb (k : Nat) (hk : k ≤ 32) : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
    Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c (shK k) ≤ 32 := by
  intro c
  have : ∀ j : Nat, Flapjack.Pancake.PanLang.sizeOfShapesWithContextHOL c (List.replicate j ShapeHOL.one) = j := by
    intro j
    induction j with
    | zero => rfl
    | succ j ih => simp [List.replicate_succ, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, ih]; omega
  simp only [shK, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, this]
  exact hk

/-! ## Leaves -/

/-- A leaf priced by the accepted analyzer or by the analyzer over the improved table. -/
def CostLeaf (c : ProgHOL 64) : Prop :=
  Wg.costFin c = some (cbd c) ∨ InitECandidate.Solver.Walk.costFinH23 c = some (cbd c)

theorem cost_cbd {c : ProgHOL 64} (h : CostLeaf c) : Cost σ guestCtx c (cbd c) := by
  rcases h with h | h
  · exact Wg.cost_guest_costA h
  · exact InitECandidate.Solver.Walk.cost_guest_costAH23 h

theorem cw_hnN {P P1 : State σ → Prop} {c : ProgHOL 64} (hn : HN P c P1)
    (hc : CostLeaf c := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    Eb.CW P c (cbd c) (fun r t => r = none ∧ P1 t) :=
  ⟨Inv.costP_of_cost (cost_cbd hc), hn⟩

theorem cw_leafN {P : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hh : Hoare σ guestCtx P c Q)
    (hc : CostLeaf c := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    Eb.CW P c (cbd c) Q :=
  ⟨Inv.costP_of_cost (cost_cbd hc), hh⟩

theorem cw_seqN {P P1 : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {a b : ProgHOL 64}
    (ha : HN P a P1) (hb : CW' P1 b (cbd b) Q)
    (hc : CostLeaf a := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    CW' P (.seq a b) (cbd (.seq a b)) Q :=
  cw_seq_eb (cw_hnN ha hc) hb

theorem cw_seqC {P P1 : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {a b : ProgHOL 64}
    (ha : Eb.CW P a (cbd a) (fun r t => r = none ∧ P1 t)) (hb : CW' P1 b (cbd b) Q) :
    CW' P (.seq a b) (cbd (.seq a b)) Q :=
  cw_seq_eb ha hb

theorem tbl_in : tbl (nm "increment_nonce") = InitECandidate.Solver.Dst.bIN := by
  have h : (Shards.finalState.1.lookup (nm "increment_nonce")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  have h1 : nm "increment_nonce" ≠ nm "encode_receipt" := by decide
  have h2 : nm "increment_nonce" ≠ nm "recover_sender_with_chain_id" := by decide
  have h3 : nm "increment_nonce" ≠ nm "encode_transaction" := by decide
  have h4 : nm "increment_nonce" ≠ nm "check_transaction" := by decide
  have h4b : nm "increment_nonce" ≠ nm "validate_transaction" := by decide
  have h5 : nm "increment_nonce" ≠ nm "calculate_blob_gas_price" := by decide
  simp [tbl, hB, h1, h2, h3, h4, h4b, h5]

theorem tbl_sab : tbl (nm "set_account_balance") = InitECandidate.Solver.Dst.bSAB := by
  have h : (Shards.finalState.1.lookup (nm "set_account_balance")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  have h1 : nm "set_account_balance" ≠ nm "encode_receipt" := by decide
  have h2 : nm "set_account_balance" ≠ nm "recover_sender_with_chain_id" := by decide
  have h3 : nm "set_account_balance" ≠ nm "encode_transaction" := by decide
  have h4 : nm "set_account_balance" ≠ nm "check_transaction" := by decide
  have h4b : nm "set_account_balance" ≠ nm "validate_transaction" := by decide
  have h5 : nm "set_account_balance" ≠ nm "calculate_blob_gas_price" := by decide
  have h6 : nm "set_account_balance" ≠ nm "increment_nonce" := by decide
  simp [tbl, hB, h1, h2, h3, h4, h4b, h5, h6]

theorem tbl_ce : tbl (nm "create_ether") = InitECandidate.Solver.Dst.bCE := by
  have h : (Shards.finalState.1.lookup (nm "create_ether")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  have h1 : nm "create_ether" ≠ nm "encode_receipt" := by decide
  have h2 : nm "create_ether" ≠ nm "recover_sender_with_chain_id" := by decide
  have h3 : nm "create_ether" ≠ nm "encode_transaction" := by decide
  have h4 : nm "create_ether" ≠ nm "check_transaction" := by decide
  have h4b : nm "create_ether" ≠ nm "validate_transaction" := by decide
  have h5 : nm "create_ether" ≠ nm "calculate_blob_gas_price" := by decide
  have h6 : nm "create_ether" ≠ nm "increment_nonce" := by decide
  have h7 : nm "create_ether" ≠ nm "set_account_balance" := by decide
  simp [tbl, hB, h1, h2, h3, h4, h4b, h5, h6, h7]

/-- A table callee. -/
theorem calleeCostP_tbl {f : MlS} {PreC : List (ValueHOL 64) → State σ → Prop}
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hneR : f ≠ nm "encode_receipt" := by decide)
    (hneIN : f ≠ nm "increment_nonce" := by decide)
    (hneSAB : f ≠ nm "set_account_balance" := by decide)
    (hneCE : f ≠ nm "create_ether" := by decide) :
    Inv.CalleeCostP σ guestCtx f PreC (tbl f) := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp hf
  by_cases h : f = nm "encode_receipt"
  · exact absurd h hneR
  by_cases h2 : f = nm "recover_sender_with_chain_id"
  · subst f
    have hne : nm "recover_sender_with_chain_id" ≠ nm "encode_receipt" := by decide
    simpa [tbl, hB, hne] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Tight2.recover_sender_cost_fast (σ := σ)))
  by_cases h3 : f = nm "encode_transaction"
  · subst f
    have hne : nm "encode_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "encode_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    simpa [tbl, hB, hne, hne2] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Tight2.encode_transaction_cost_fast (σ := σ)))
  by_cases h4 : f = nm "check_transaction"
  · subst f
    have hne : nm "check_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "check_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "check_transaction" ≠ nm "encode_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.M6.PtCFast2.check_transaction_fast (σ := σ)))
  by_cases h4b : f = nm "validate_transaction"
  · subst f
    have hne : nm "validate_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "validate_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "validate_transaction" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "validate_transaction" ≠ nm "check_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.M6.PtCFast2.validate_transaction_fast (σ := σ)))
  by_cases h5 : f = nm "calculate_blob_gas_price"
  · subst f
    have hne : nm "calculate_blob_gas_price" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "calculate_blob_gas_price" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "calculate_blob_gas_price" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "calculate_blob_gas_price" ≠ nm "check_transaction" := by decide
    have hne4b : nm "calculate_blob_gas_price" ≠ nm "validate_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Divm.BlobFast.calc_blob_cost_fast (σ := σ)))
  by_cases h6 : f = nm "get_account"
  · subst f
    have hne : nm "get_account" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "get_account" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "get_account" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "get_account" ≠ nm "check_transaction" := by decide
    have hne4b : nm "get_account" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "get_account" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "get_account" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "get_account" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "get_account" ≠ nm "create_ether" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Band3.GetAcctFast.get_account_cost (σ := σ)))
  by_cases h7 : f = nm "keccak256"
  · subst f
    have hne : nm "keccak256" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "keccak256" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "keccak256" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "keccak256" ≠ nm "check_transaction" := by decide
    have hne4b : nm "keccak256" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "keccak256" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "keccak256" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "keccak256" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "keccak256" ≠ nm "create_ether" := by decide
    have hne9 : nm "keccak256" ≠ nm "get_account" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast (σ := σ)))
  by_cases h8 : f = nm "compute_contract_address"
  · subst f
    have hne : nm "compute_contract_address" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "compute_contract_address" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "compute_contract_address" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "compute_contract_address" ≠ nm "check_transaction" := by decide
    have hne4b : nm "compute_contract_address" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "compute_contract_address" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "compute_contract_address" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "compute_contract_address" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "compute_contract_address" ≠ nm "create_ether" := by decide
    have hne9 : nm "compute_contract_address" ≠ nm "get_account" := by decide
    have hne10 : nm "compute_contract_address" ≠ nm "keccak256" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9, hne10] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Tight2.compute_contract_address_cost_fast (σ := σ)))
  by_cases h9 : f = nm "udiv_small5"
  · subst f
    have hne : nm "udiv_small5" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "udiv_small5" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "udiv_small5" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "udiv_small5" ≠ nm "check_transaction" := by decide
    have hne4b : nm "udiv_small5" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "udiv_small5" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "udiv_small5" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "udiv_small5" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "udiv_small5" ≠ nm "create_ether" := by decide
    have hne9 : nm "udiv_small5" ≠ nm "get_account" := by decide
    have hne10 : nm "udiv_small5" ≠ nm "keccak256" := by decide
    have hne11 : nm "udiv_small5" ≠ nm "compute_contract_address" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9, hne10, hne11] using
      (Inv.calleeCostP_of_calleeCost (Pre := PreC) (InitECandidate.Solver.Tight2.udiv_small5_cost_fast (σ := σ)))
  cases hh : InitECandidate.Solver.Walk.hFind23 f with
  | some B' =>
    have : tbl f = B' := by simp [tbl, hB, h, h2, h3, h4, h4b, h5, h6, h7, h8, h9, hneIN, hneSAB, hneCE, hh]
    rw [this]
    exact Inv.calleeCostP_of_calleeCost (InitECandidate.Solver.Walk.hFind23_cost hh)
  | none =>
    have : tbl f = B := by simp [tbl, hB, h, h2, h3, h4, h4b, h5, h6, h7, h8, h9, hneIN, hneSAB, hneCE, hh]
    rw [this]
    exact Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (Wire.tbLe_of_eq hB))

/-- A table callee (plain cost). -/
theorem calleeCost_tbl {f : MlS}
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hneR : f ≠ nm "encode_receipt" := by decide)
    (hneIN : f ≠ nm "increment_nonce" := by decide)
    (hneSAB : f ≠ nm "set_account_balance" := by decide)
    (hneCE : f ≠ nm "create_ether" := by decide) :
    CalleeCost σ guestCtx f (tbl f) := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp hf
  by_cases h : f = nm "encode_receipt"
  · exact absurd h hneR
  by_cases h2 : f = nm "recover_sender_with_chain_id"
  · subst f
    have hne : nm "recover_sender_with_chain_id" ≠ nm "encode_receipt" := by decide
    simpa [tbl, hB, hne] using
      (InitECandidate.Solver.Tight2.recover_sender_cost_fast (σ := σ))
  by_cases h3 : f = nm "encode_transaction"
  · subst f
    have hne : nm "encode_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "encode_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    simpa [tbl, hB, hne, hne2] using
      (InitECandidate.Solver.Tight2.encode_transaction_cost_fast (σ := σ))
  by_cases h4 : f = nm "check_transaction"
  · subst f
    have hne : nm "check_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "check_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "check_transaction" ≠ nm "encode_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3] using
      (InitECandidate.Solver.M6.PtCFast2.check_transaction_fast (σ := σ))
  by_cases h4b : f = nm "validate_transaction"
  · subst f
    have hne : nm "validate_transaction" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "validate_transaction" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "validate_transaction" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "validate_transaction" ≠ nm "check_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4] using
      (InitECandidate.Solver.M6.PtCFast2.validate_transaction_fast (σ := σ))
  by_cases h5 : f = nm "calculate_blob_gas_price"
  · subst f
    have hne : nm "calculate_blob_gas_price" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "calculate_blob_gas_price" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "calculate_blob_gas_price" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "calculate_blob_gas_price" ≠ nm "check_transaction" := by decide
    have hne4b : nm "calculate_blob_gas_price" ≠ nm "validate_transaction" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b] using
      (InitECandidate.Solver.Divm.BlobFast.calc_blob_cost_fast (σ := σ))
  by_cases h6 : f = nm "get_account"
  · subst f
    have hne : nm "get_account" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "get_account" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "get_account" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "get_account" ≠ nm "check_transaction" := by decide
    have hne4b : nm "get_account" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "get_account" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "get_account" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "get_account" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "get_account" ≠ nm "create_ether" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8] using
      (InitECandidate.Solver.Band3.GetAcctFast.get_account_cost (σ := σ))
  by_cases h7 : f = nm "keccak256"
  · subst f
    have hne : nm "keccak256" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "keccak256" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "keccak256" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "keccak256" ≠ nm "check_transaction" := by decide
    have hne4b : nm "keccak256" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "keccak256" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "keccak256" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "keccak256" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "keccak256" ≠ nm "create_ether" := by decide
    have hne9 : nm "keccak256" ≠ nm "get_account" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9] using
      (InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast (σ := σ))
  by_cases h8 : f = nm "compute_contract_address"
  · subst f
    have hne : nm "compute_contract_address" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "compute_contract_address" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "compute_contract_address" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "compute_contract_address" ≠ nm "check_transaction" := by decide
    have hne4b : nm "compute_contract_address" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "compute_contract_address" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "compute_contract_address" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "compute_contract_address" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "compute_contract_address" ≠ nm "create_ether" := by decide
    have hne9 : nm "compute_contract_address" ≠ nm "get_account" := by decide
    have hne10 : nm "compute_contract_address" ≠ nm "keccak256" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9, hne10] using
      (InitECandidate.Solver.Tight2.compute_contract_address_cost_fast (σ := σ))
  by_cases h9 : f = nm "udiv_small5"
  · subst f
    have hne : nm "udiv_small5" ≠ nm "encode_receipt" := by decide
    have hne2 : nm "udiv_small5" ≠ nm "recover_sender_with_chain_id" := by decide
    have hne3 : nm "udiv_small5" ≠ nm "encode_transaction" := by decide
    have hne4 : nm "udiv_small5" ≠ nm "check_transaction" := by decide
    have hne4b : nm "udiv_small5" ≠ nm "validate_transaction" := by decide
    have hne5 : nm "udiv_small5" ≠ nm "calculate_blob_gas_price" := by decide
    have hne6 : nm "udiv_small5" ≠ nm "increment_nonce" := by decide
    have hne7 : nm "udiv_small5" ≠ nm "set_account_balance" := by decide
    have hne8 : nm "udiv_small5" ≠ nm "create_ether" := by decide
    have hne9 : nm "udiv_small5" ≠ nm "get_account" := by decide
    have hne10 : nm "udiv_small5" ≠ nm "keccak256" := by decide
    have hne11 : nm "udiv_small5" ≠ nm "compute_contract_address" := by decide
    simpa [tbl, hB, hne, hne2, hne3, hne4, hne4b, hne5, hne6, hne7, hne8, hne9, hne10, hne11] using
      (InitECandidate.Solver.Tight2.udiv_small5_cost_fast (σ := σ))
  cases hh : InitECandidate.Solver.Walk.hFind23 f with
  | some B' =>
    have : tbl f = B' := by simp [tbl, hB, h, h2, h3, h4, h4b, h5, h6, h7, h8, h9, hneIN, hneSAB, hneCE, hh]
    rw [this]
    exact InitECandidate.Solver.Walk.hFind23_cost hh
  | none =>
    have : tbl f = B := by simp [tbl, hB, h, h2, h3, h4, h4b, h5, h6, h7, h8, h9, hneIN, hneSAB, hneCE, hh]
    rw [this]
    exact Wire.calleeCost_guest (Wire.tbLe_of_eq hB)

theorem hszW (sh : ShapeHOL) (h : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32) :
    ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL (shapeOfHOLExact v) sh = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32 := by
  intro t v hv
  rw [(shapeEqHOL_eq_true _ _).mp hv]
  exact h _

theorem hszW' (sh : ShapeHOL) (h : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32) :
    ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL sh (shapeOfHOLExact v) = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32 := by
  intro t v hv
  rw [← (shapeEqHOL_eq_true _ _).mp hv]
  exact h _

theorem sz_one : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
    Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c .one ≤ 32 := by
  intro c; simp [Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL]


/-- A precondition covered state by state. -/
theorem cw_pre_ex {P' : State σ → Prop} {c : ProgHOL 64} {B : Nat} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (h : ∀ s : State σ, InCtx s guestCtx → P' s → ∃ P : State σ → Prop, P s ∧ CW' P c B Q) : CW' P' c B Q :=
  ⟨fun s hs hp hg => by obtain ⟨P, hP, hc⟩ := h s hs hp; exact hc.1 s hs hP hg,
   fun s hs hp ht => by obtain ⟨P, hP, hc⟩ := h s hs hp; exact hc.2 s hs hP ht⟩

/-! ## Binders of the walk `PA` -/

section pa
variable {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem cw_decT {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} {w : BitVec 64}
    (he : ∀ s : State σ, PA E En S s → ∀ v, ev s e = some v → v = .val (.word w))
    (hk : CW' (PA E (En.set n (.val (.word w))) S) body (cbd body) QT) :
    CW' (PA E En S) (.dec n sh e body) (cbd (.dec n sh e body)) QT :=
  ⟨amortFrom_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      have := he s hP v hv
      subst this
      exact pa_set hP n _,
   hdecT hQT he hk.2⟩

theorem cw_decF {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} (hn : En n = none)
    (hk : CW' (PA E En S) body (cbd body) QT) :
    CW' (PA E En S) (.dec n sh e body) (cbd (.dec n sh e body)) QT :=
  ⟨amortFrom_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      exact pa_set_other hP hn v,
   hdecF hQT hn hk.2⟩

theorem cw_decW {n : MlS} (hQT : ResIns n QT) {e : ExpHOL 64} {body : ProgHOL 64}
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set n (.val (.word w))) S) body (cbd body) QT) :
    CW' (PA E En S) (.dec n .one e body) (cbd (.dec n .one e body)) QT :=
  ⟨amortFrom_dec fun s hs hP v hv hsh => by
      obtain ⟨w, rfl⟩ := val_of_shapeEq_one hsh
      exact (hk w).1.pre fun t _ ht => by subst ht; exact pa_set hP n _,
   hdecW hQT fun w => (hk w).2⟩

/-- A binder `var rn = f(args); k` of a table callee: the result is a word `w`, the continuation sees `SW w`. -/
theorem cw_decCallW {rn f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {SW : BitVec 64 → FS}
    (hQ : ResIns rn QT)
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      (∀ w : BitVec 64, Hoare σ guestCtx (PA E (En.set rn (.val (.word w))) (SW w)) k' Q') →
      Hoare σ guestCtx (PA E En S) (.decCall rn .one f args k') Q')
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set rn (.val (.word w))) (SW w)) k (cbd k) QT)
    (hneR : f ≠ nm "encode_receipt" := by decide)
    (hneIN : f ≠ nm "increment_nonce" := by decide)
    (hneSAB : f ≠ nm "set_account_balance" := by decide)
    (hneCE : f ≠ nm "create_ether" := by decide) :
    CW' (PA E En S) (.decCall rn .one f args k) (cbd (.decCall rn .one f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => ∃ w, v = .val (.word w) ∧ PB E (SW w) t) (Ek := fun v => En.set rn v)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ sz_one) (calleeCostP_tbl hf hneR hneIN hneSAB hneCE) (fun _ _ _ _ _ _ => trivial) ?_
  · intro k' Q' hQ' hk'
    exact hrule k' Q' hQ' fun w => hoare_pre (hk' (.val (.word w)) ((shapeEqHOL_eq_true _ _).mpr (shapeOf_val _))) fun t _ ht => ⟨⟨w, rfl, ht.1⟩, ht.2⟩
  · intro v t l c ⟨w, hv, hb⟩
    exact ⟨w, hv, pb_loc hb l c⟩
  · intro s st v hlk
    exact lke_set (lke_restore hlk) rn v
  · intro v t w hl hlw ⟨w', hv, hb⟩
    have h1 := hl rn v (env_set_self _ _ _)
    rw [h1] at hlw
    obtain rfl : v = w := Option.some.inj hlw
    exact ⟨w', hv, hb⟩
  · intro v hv
    obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hv
    refine cw_pre (hk w) fun t _ ht => ?_
    obtain ⟨⟨w', hw', hb⟩, hl⟩ := ht
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
    subst hw'
    exact ⟨hb, hl⟩

/-- The same for a result of any shape and a continuation indexed by the value. -/
theorem cw_decCallV {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64} {SV : ValueHOL 64 → FS}
    (hQ : ResIns rn QT)
    (hsz : ∀ c : Flapjack.Pancake.PanLang.StructContextExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32 := by first | exact sz_one | exact sz_comb 2 (by norm_num) | exact sz_comb 3 (by norm_num) | exact sz_comb 4 (by norm_num) | exact sz_comb 5 (by norm_num))
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      (∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true →
        Hoare σ guestCtx (PA E (En.set rn v) (SV v)) k' Q') →
      Hoare σ guestCtx (PA E En S) (.decCall rn sh f args k') Q')
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : ∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true → CW' (PA E (En.set rn v) (SV v)) k (cbd k) QT)
    (hneR : f ≠ nm "encode_receipt" := by decide)
    (hneIN : f ≠ nm "increment_nonce" := by decide)
    (hneSAB : f ≠ nm "set_account_balance" := by decide)
    (hneCE : f ≠ nm "create_ether" := by decide) :
    CW' (PA E En S) (.decCall rn sh f args k) (cbd (.decCall rn sh f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => PB E (SV v) t) (Ek := fun v => En.set rn v)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ hsz) (calleeCostP_tbl hf hneR hneIN hneSAB hneCE) (fun _ _ _ _ _ _ => trivial) hk
  · intro k' Q' hQ' hk'
    exact hrule k' Q' hQ' fun v hv => hk' v hv
  · intro v t l c hb
    exact pb_loc hb l c
  · intro s st v hlk
    exact lke_set (lke_restore hlk) rn v
  · intro v t w hl hlw hb
    have h1 := hl rn v (env_set_self _ _ _)
    rw [h1] at hlw
    obtain rfl : v = w := Option.some.inj hlw
    exact hb

/-- An untracked result. -/
theorem cw_decCallU {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64} {S' : FS}
    (hQ : ResIns rn QT) (hrn : En rn = none)
    (hsz : ∀ c : Flapjack.Pancake.PanLang.StructContextExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32 := by first | exact sz_one | exact sz_comb 2 (by norm_num) | exact sz_comb 3 (by norm_num) | exact sz_comb 4 (by norm_num) | exact sz_comb 5 (by norm_num))
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      Hoare σ guestCtx (PA E En S') k' Q' → Hoare σ guestCtx (PA E En S) (.decCall rn sh f args k') Q')
    (hex : ∃ v0 : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v0) sh = true := by
      first
        | exact ⟨.val (.word 0), (shapeEqHOL_eq_true _ _).mpr (shapeOf_val _)⟩
        | exact ⟨wv [0, 0], shEq_wv _ _ rfl⟩ | exact ⟨wv [0, 0, 0], shEq_wv _ _ rfl⟩
        | exact ⟨wv [0, 0, 0, 0], shEq_wv _ _ rfl⟩ | exact ⟨wv [0, 0, 0, 0, 0], shEq_wv _ _ rfl⟩)
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : CW' (PA E En S') k (cbd k) QT)
    (hneR : f ≠ nm "encode_receipt" := by decide)
    (hneIN : f ≠ nm "increment_nonce" := by decide)
    (hneSAB : f ≠ nm "set_account_balance" := by decide)
    (hneCE : f ≠ nm "create_ether" := by decide) :
    CW' (PA E En S) (.decCall rn sh f args k) (cbd (.decCall rn sh f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun _ t => PB E S' t) (Ek := fun _ => En)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ hsz) (calleeCostP_tbl hf hneR hneIN hneSAB hneCE) (fun _ _ _ _ _ _ => trivial) (fun _ _ => hk)
  · intro k' Q' hQ' hk'
    obtain ⟨v0, hv0⟩ := hex
    exact hrule k' Q' hQ' (fun t hs ht => hk' v0 hv0 t hs ⟨ht.1, ht.2⟩)
  · intro v t l c hb
    exact pb_loc hb l c
  · intro s st v hlk
    exact lke_set_other (lke_restore hlk) hrn v
  · intro v t w hl hlw hb
    exact hb

end pa

end InitECandidate.Solver.MemSafe.PtC
