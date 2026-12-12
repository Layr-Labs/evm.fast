import InitECandidate.Solver.PayloadDecoder.SliceHeap
import InitECandidate.Solver.PayloadDecoder.CappedSliceLoop
import InitECandidate.Solver.PayloadDecoder.EarlyExitLoop
import InitECandidate.Solver.PayloadDecoder.DecoderRows
import InitECandidate.Solver.MemSafe.Rec.TxAcc
import InitECandidate.Solver.Walk.HFind

/-! Uniform caps for all four list loops in the installed access-list,
authorization-list and blob-hash decoders, using `EarlyExitLoop` (`fixedBytesLoop_cost`
and `tx_scalar_word_cost_fast`). -/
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

private theorem slicesPrice : CalleeCost σ guestCtx (nm "rlp_list_to_slices")
    743331320004 :=
  (show FastRlpOrd.lsPOrd = 743331320004 by decide) ▸ FastRlpOrd.ls_callee_ord
private theorem allocPrice : CalleeCost σ guestCtx (nm "alloc") 2 := tableCost (by decide)

private theorem decoder_fixed_cost {lst buf i v : MlS} {cap T S A : Nat}
    {args : List (ExpHOL 64)} {tail : ProgHOL 64}
    (hbuf : buf ≠ lst) (hi : i ≠ lst) (hv_lst : v ≠ lst) (hv_i : v ≠ i) (hcap64 : cap < 2 ^ 64)
    (hret : FunRet σ guestCtx (nm "rlp_list_to_slices") (fun _ w =>
      ∃ (arr : ValueHOL 64) (n : BitVec 64), w = .rStruct [arr, .val (.word n)] ∧ n.toNat ≤ cap))
    (hs : CalleeCost σ guestCtx (nm "rlp_list_to_slices") S)
    (ha : CalleeCost σ guestCtx (nm "alloc") A)
    (ht : Cost σ guestCtx tail T) :
    Cost σ guestCtx
      (decoder lst buf i 32 args
        (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
          (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
            (.assign .local i (.op .add [lv i, cw 1]))))
        tail)
      (1 + S + (1 + A + (cap * (bFixedIterCont + 1) + bFixedIterExit + 1 + T))) := by
  apply AcceptedLoopRules.cost_of_costP_true
  unfold decoder
  refine AcceptedCallReturnCost.costP_decCallRet hs hret fun s _ _ vs _ _ w st hret' _ _ => ?_
  obtain ⟨arr, n, rfl, hcap⟩ := hret'
  refine AcceptedCallReturnCost.costP_decCallRet ha (funRet_true _) fun t _ he _ _ _ v2 st2 _ _ _ => ?_
  subst t
  refine AcceptedLoopRules.costP_dec fun u _ he _ _ _ => ?_
  subst u
  refine (fixedBytesLoop_cost (lst := lst) (buf := buf) (i := i) (v := v) (cap := cap)
    hi hv_lst hv_i hcap64 ht).pre ?_
  rintro s _ rfl
  refine ⟨arr, n, ?_, hcap⟩
  rw [lk_set_ne _ _ hi, lk_set_ne _ _ hbuf]
  exact lk_set_self _ _ _

private theorem acFin_cost : Cost σ guestCtx acFin 0 := by
  unfold acFin acSt
  exact (cost_dec (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_assign _ _ _))))).mono (by omega)

private theorem slotsPrice : Cost σ guestCtx acSlots 1716805149057 :=
  decoder_fixed_cost (lst := nm "slots") (buf := nm "keys") (i := nm "j") (v := nm "k")
    (cap := 15728640) (tail := acFin)
    (by decide) (by decide) (by decide) (by decide) (by decide)
    sliceReturns slicesPrice allocPrice acFin_cost

private theorem accessBody : Cost σ guestCtx acLoop 4606378566765 := by
  have hitem : CalleeCost σ guestCtx (nm "rlp_item") 715414032566 :=
    (show InitECandidate.Solver.Rlp.TwFast16.bRiOrd = 715414032566 by decide) ▸
      InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord
  have hfixed : CalleeCost σ guestCtx (nm "tx_fixed_bytes") 715414032567 :=
    (show FastRlpOrd.bTxFixedBytesOrd = 715414032567 by decide) ▸ FastRlpOrd.tx_fixed_bytes_ord
  have hlist : CalleeCost σ guestCtx (nm "tx_list_item") 715414032567 :=
    (show FastRlpOrd.bTxListItemOrd = 715414032567 by decide) ▸ FastRlpOrd.tx_list_item_ord
  have hguard (s : String) (f v : Nat) : Cost σ guestCtx (acG s f v) 0 :=
    cost_ite (cost_raise _ _) cost_skip
  exact (cost_decCall hitem (cost_seq (hguard "it" 0 1) (cost_decCall slicesPrice
    (cost_seq (hguard "ent" 1 2) (cost_decCall hfixed (cost_decCall hlist slotsPrice)))))).mono (by omega)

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
    72452075530088265014 := by
  apply fromBody code_decode_access_list
  exact decoder_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 24)
    (body := acLoop) (tail := acRet) (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide)) accessBody (cost_return _)

private theorem authBody : Cost σ guestCtx auLoop 5854308763149 := by
  have hitem : CalleeCost σ guestCtx (nm "rlp_item") 715414032566 :=
    (show InitECandidate.Solver.Rlp.TwFast16.bRiOrd = 715414032566 by decide) ▸
      InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord
  have hfixed : CalleeCost σ guestCtx (nm "tx_fixed_bytes") 715414032567 :=
    (show FastRlpOrd.bTxFixedBytesOrd = 715414032567 by decide) ▸ FastRlpOrd.tx_fixed_bytes_ord
  have hu256 : CalleeCost σ guestCtx (nm "tx_scalar_u256") 749773770950 :=
    (show FastRlpOrd.bTxScalarU256Ord = 749773770950 by decide) ▸ FastRlpOrd.tx_scalar_u256_ord
  have hword : CalleeCost σ guestCtx (nm "tx_scalar_word") bTxScalarWordFast := tx_scalar_word_cost_fast
  have hguard (s : String) (f v : Nat) : Cost σ guestCtx (auGuard s f v) 0 :=
    cost_ite (cost_raise _ _) cost_skip
  unfold auLoop auEnt auSa auS0 auS1 auS2 auS3 auS4 auS5 auSt
  exact (cost_decCall hitem (cost_seq (hguard "it" 0 1) (cost_decCall slicesPrice
    (cost_seq (hguard "ent" 1 6) (cost_dec (cost_decCall hu256 (cost_seq (cost_store _ _)
      (cost_decCall hfixed (cost_seq (cost_store _ _)
        (cost_decCall hword (cost_seq (cost_store _ _)
          (cost_seq (cost_call (Bh := 0) hword (by intro _ _ _ _ h; cases h)) (cost_seq (cost_store _ _)
            (cost_decCall hu256 (cost_seq (cost_store _ _)
              (cost_decCall hu256 (cost_seq (cost_store _ _) (cost_assign _ _ _)))))))))))))))))).mono
    (by unfold bTxScalarWordFast bTxScalarItem; omega)

theorem authorizationCost : CalleeCost σ guestCtx (nm "decode_authorizations")
    92080321582071699158 := by
  apply fromBody code_decode_authorizations
  exact decoder_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 120)
    (body := auLoop) (tail := auRet) (B := 5854308763149)
    (by decide) (by decide) sliceReturns slicesPrice allocPrice
    (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (stepsB_sound _ true _ (by decide)) authBody (cost_return _)

theorem blobCost : CalleeCost σ guestCtx (nm "decode_blob_hashes")
    1716805149057 := by
  apply fromBody code_decode_blob_hashes
  exact decoder_fixed_cost (lst := nm "lst") (buf := nm "buf") (i := nm "i") (v := nm "h")
    (cap := 15728640) (tail := bhRet)
    (by decide) (by decide) (by decide) (by decide) (by decide)
    sliceReturns slicesPrice allocPrice (cost_return _)

#print axioms accessCost
#print axioms authorizationCost
#print axioms blobCost
end PayloadDecoder
