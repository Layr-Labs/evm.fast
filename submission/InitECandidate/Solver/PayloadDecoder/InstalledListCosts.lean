import InitECandidate.Solver.PayloadDecoder.SliceHeap
import InitECandidate.Solver.PayloadDecoder.CappedSliceLoop
import InitECandidate.Solver.PayloadDecoder.DecoderRows
import InitECandidate.Solver.MemSafe.Rec.TxAcc
import InitECandidate.Solver.Walk.HFind

/-! Uniform caps for all four list loops in the installed access-list,
authorization-list and blob-hash decoders. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Rec InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe.WaveHelpers (domLow_guestCtx)

variable {σ : Type}

private theorem sliceReturns : FunRet σ guestCtx (nm "rlp_list_to_slices")
    (fun _ v => ∃ (arr : ValueHOL 64) (n : BitVec 64),
      v = .rStruct [arr,.val (.word n)] ∧ n.toNat ≤ 15728640) := by
  intro vs body callee shape hl s hs hloc _ v hr
  exact sliceHeapCount vs body callee shape hl s hs hloc (.returned v) hr v rfl

def innerBody : ProgHOL 64 := match acInner with | .while _ b => b | _ => .skip

private theorem slicesPrice : CalleeCost σ guestCtx (nm "rlp_list_to_slices")
    13709535612240 := calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
private theorem allocPrice : CalleeCost σ guestCtx (nm "alloc") 2 := tableCost (by decide)

private theorem slotsPrice : Cost σ guestCtx acSlots
    (1 + 13709535612240 +
      (1 + 2 + ((15728640 + 1) * (25975962212657 + 1) + 0))) :=
  decoder_cost (lst := nm "slots") (buf := nm "keys") (i := nm "j") (size := 32)
    (body := innerBody) (tail := acFin)
    (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide))
    (CompactCostReplay.program_cost InitECandidate.Solver.Walk.HChunk.hd22_sound (by decide_cbv))
    (CompactCostReplay.program_cost prices_sound (by decide_cbv))

private theorem accessBody : Cost σ guestCtx acLoop
    408566689207104339706 := by
  have hitem : CalleeCost σ guestCtx (nm "rlp_item") 25838523259146 := calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hfixed : CalleeCost σ guestCtx (nm "tx_fixed_bytes") 25838523259147 := calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hlist : CalleeCost σ guestCtx (nm "tx_list_item") 25838523259147 := calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hguard (s : String) (f v : Nat) : Cost σ guestCtx (acG s f v) 0 :=
    cost_ite (cost_raise _ _) cost_skip
  exact cost_decCall hitem (cost_seq (hguard "it" 0 1) (cost_decCall slicesPrice
    (cost_seq (hguard "ent" 1 2) (cost_decCall hfixed (cost_decCall hlist slotsPrice)))))

private theorem fromBody {f : MlS} {p : ProgHOL 64} {params shape B}
    (hc : guestCode f = some (params,p,shape)) (hp : Cost σ guestCtx p B) :
    CalleeCost σ guestCtx f B := by
  intro vs body callee rs hl
  obtain ⟨ps,he⟩ := lookupCode_some hl
  rw [guestCtx_code,hc] at he
  have same : body = p := (congrArg (fun row => row.2.1) (Option.some.inj he)).symm
  subst body
  exact hp

theorem accessCost : CalleeCost σ guestCtx (nm "decode_access_list")
    6426198779097132518329060431 := by
  apply fromBody code_decode_access_list
  exact decoder_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 24)
    (body := acLoop) (tail := acRet) (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide)) accessBody (cost_return _)

theorem authorizationCost : CalleeCost σ guestCtx (nm "decode_authorizations")
    580287492396177945192876586 := by
  apply fromBody code_decode_authorizations
  exact decoder_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 120)
    (body := auLoop) (tail := auRet) (B := 36893682829696744661)
    (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide))
    (CompactCostReplay.program_cost InitECandidate.Solver.Walk.HChunk.hd22_sound (by decide_cbv)) (cost_return _)

theorem blobCost : CalleeCost σ guestCtx (nm "decode_blob_hashes")
    408566597981998950022 := by
  apply fromBody code_decode_blob_hashes
  exact decoder_cost (lst := nm "lst") (buf := nm "buf") (i := nm "i") (size := 32)
    (body := dbhLoop) (tail := bhRet) (B := 25975962212657)
    (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide))
    (CompactCostReplay.program_cost InitECandidate.Solver.Walk.HChunk.hd22_sound (by decide_cbv)) (cost_return _)

#print axioms accessCost
#print axioms authorizationCost
#print axioms blobCost
end PayloadDecoder
