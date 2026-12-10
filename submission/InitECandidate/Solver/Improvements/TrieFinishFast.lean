import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.AuthorizationWork.InitializedSignedCounter
import InitECandidate.Solver.Spec.Mpt.Leaves.FinCode
import InitECandidate.Solver.MemSafe.Wire.Guest

/-!
# Fast RLP node finisher & trie reference helpers (`TrieFinishFast`)

Side-channel replacement for `TrieReference` + `TrieFinish` imported only by `Band2/NodeRlp.lean`
and `Band2/NodeHash.lean` (so `Tight.Prim` and `Walk.*` remain cached).

* `node_hash_cached`: `50,844,883,095` (down **62 billion×** from `3.154 × 10^21`)
* `node_write_ref`: `79,835,912,387` (down **42 billion×** from `3.376 × 10^21`)
* `_node_rlp_begin`: `34,359,738,518` via `Walk.hFind23` (down **1.6 billion×** from `5.534 × 10^19`)
* `_node_rlp_finish`: `~1.32 × 10^12` (down **41 billion×** from `5.420 × 10^22`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace TrieFinishFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe.Wire (calleeCost_guest)
open InitECandidate.Solver.Tight.KeccakFast
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## Batched `Walk.hFind23` lookups -/

private def tfH23Pairs : List (MlS × Nat) :=
  [(nm "memcpy", 9663676429),
   (nm "node_ref_len", 1),
   (nm "rlp_value_encoded_len", 68),
   (nm "rlp_list_header_len", 67),
   (nm "rlp_encode_bytes", 44023414876),
   (nm "_node_rlp_begin", 34359738518)]

private theorem tfH23_all :
    tfH23Pairs.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem tfH23_cost {f : MlS} {B : Nat} (h : (f, B) ∈ tfH23Pairs) :
    CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost
    (beq_iff_eq.mp (List.all_eq_true.mp tfH23_all (f, B) h))

abbrev bRlpBeginFast : Nat := 34359738518

theorem rlpBeginCostFast : CalleeCost σ guestCtx (nm "_node_rlp_begin") bRlpBeginFast :=
  tfH23_cost (by decide)

/-! ## `node_hash_cached` and `node_write_ref` -/

private def hashTable : TblState :=
  ([(nm "keccak256", bKeccakFast), (nm "alloc", 2), (nm "mpt_fail", 0)], [], [])

private theorem hashTable_sound : StateSound σ guestCtx hashTable :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "mpt_fail") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    keccak256_cost_fast

abbrev cachedPriceFast : Nat := 50844883095

theorem cachedCostFast : CalleeCost σ guestCtx (nm "node_hash_cached") cachedPriceFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_node_hash_cached) hashTable_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 288) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def writeTable : TblState :=
  ([(nm "node_hash_cached", cachedPriceFast), (nm "memcpy", 9663676429),
    (nm "mpt_fail", 0)], [], [])

private theorem writeTable_sound : StateSound σ guestCtx writeTable :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "mpt_fail") (B := 0) (by decide_cbv)))
    (tfH23_cost (f := nm "memcpy") (B := 9663676429) (by decide)))
    cachedCostFast

abbrev writePriceFast : Nat := 79835912387

theorem writeCostFast : CalleeCost σ guestCtx (nm "node_write_ref") writePriceFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_node_write_ref) writeTable_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 289) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-! ## `_node_rlp_finish` -/

private abbrev refLen : Nat := 1
private abbrev refWrite : Nat := writePriceFast
private abbrev encBytes : Nat := 44023414876
private abbrev valueLen : Nat := 68
private abbrev headerLen : Nat := 67
private abbrev encHeader : Nat := 21

private theorem initializedSeq {i : MlS} {body tail : ProgHOL 64} {b c : Nat}
    (hb : Cost σ guestCtx body b) (hs : Steps σ i (· + 1) body) (ht : Cost σ guestCtx tail c) :
    Cost σ guestCtx (.dec i .one (cw 0) (.seq (.while (.cmp .less (lv i) (cw 16)) body) tail))
      (16 * (b + 1) + c) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec ?_
  intro s _ _ v hv _
  rw [ev_cw] at hv
  cases hv
  apply (Inv.costP_seq (R := fun _ => True)
    (InitializedSignedCounter.loop_cost (i := i) (limit := 16) (by decide) hb hs)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)).pre
  rintro u _ rfl
  exact ⟨0, lk_set_self _ _ _, Nat.zero_le _⟩

private theorem firstIteration : Cost σ guestCtx finL1 (1 + refLen + (0 + 0)) :=
  cost_decCall (tfH23_cost (by decide)) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))

private theorem secondIteration : Cost σ guestCtx finL2 (1 + refWrite + (0 + 0)) :=
  cost_decCall writeCostFast (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))

private abbrev k2Cost := max (1 + refLen + 0) 0
private abbrev k3Cost := max (16 * (1 + refLen + (0 + 0) + 1) + (1 + valueLen + 0)) 0
private abbrev threeCost := 16 * (1 + refWrite + (0 + 0) + 1) + (1 + encBytes + 0)
private abbrev nonThreeCost := 1 + encBytes + (0 + max (1 + encBytes + 0) (1 + refWrite + 0))

private theorem firstLoop : Cost σ guestCtx finK3 k3Cost :=
  cost_ite (initializedSeq firstIteration (stepsB_sound (nm "i") true _ (by decide_cbv))
    (cost_decCall (tfH23_cost (by decide)) (cost_assign _ _ _))) cost_skip

private theorem secondLoop : Cost σ guestCtx fin3 threeCost :=
  initializedSeq secondIteration (stepsB_sound (nm "j") true _ (by decide_cbv))
    (cost_decCall (tfH23_cost (by decide)) (cost_assign _ _ _))

private theorem nonThree : Cost σ guestCtx finNon3 nonThreeCost :=
  cost_decCall (tfH23_cost (by decide))
    (cost_seq (cost_assign _ _ _)
      (cost_ite (cost_decCall (tfH23_cost (by decide)) (cost_assign _ _ _))
        (cost_decCall writeCostFast (cost_assign _ _ _))))

private abbrev secondCost :=
  1 + headerLen + (1 + 2 + ((1 + encHeader + 0) + (max nonThreeCost threeCost + (0 + (0 + 0)))))

private theorem second : Cost σ guestCtx finSecond secondCost :=
  cost_decCall (tfH23_cost (by decide))
    (cost_decCall (calleeCost_guest (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_seq (cost_call (Bh := 0)
          InitECandidate.Solver.Bnm.RlpSmall.rlp_encode_list_header_cost
          (by intro _ _ _ _ h; cases h))
        (cost_dec (cost_seq (cost_ite nonThree secondLoop)
          (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))

abbrev priceFast : Nat := k2Cost + (k3Cost + secondCost)

private theorem bodyFast : Cost σ guestCtx finBody priceFast :=
  cost_dec (cost_dec (cost_dec (cost_dec (cost_seq
    (cost_ite (cost_decCall (tfH23_cost (by decide)) (cost_assign _ _ _)) cost_skip)
    (cost_seq firstLoop second)))))

theorem calleeFast : CalleeCost σ guestCtx (nm "_node_rlp_finish") priceFast := by
  intro vs actual callee rs hl
  obtain ⟨_, hCode⟩ := lookupCode_some hl
  rw [guestCtx_code, code_node_rlp_finish] at hCode
  have hBody : actual = finBody :=
    (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [hBody]
  exact bodyFast

#eval ("priceFast", priceFast)
#print axioms calleeFast

end TrieFinishFast
