import InitECandidate.Solver.Rlp.TwFast16
import InitECandidate.Solver.Rlp.Slices
import InitECandidate.Solver.Copy.Stride
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.Walk.HFind23

/-!
# Fast unconditional `rlp_list_to_slices` (`743.3B`) and `tx_*` RLP item helpers (`715.4B`)

Uses `Rlp.TwFast16.lc_callee_ord` (`715.4B`), `Rlp.HdrFast.itu_callee_fast` (`11`), and stride-16
`CopyS.cost_while_addrD` on `Rlp.lb_hits` (`27.9B`) to drop `rlp_list_to_slices` from `13.71T`
to `743.3B` (`18.4×`), and replays `tx_scalar_item`, `tx_fixed_bytes`, `tx_list_item`,
`tx_scalar_u256` over `Rlp.TwFast16.ri_callee_ord` (`715.4B` vs `25.84T`, `36.1×` drop!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace PayloadDecoder.FastRlpOrd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.TwFast16 InitECandidate.Solver.Rlp.HdrFast
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `rlp_list_to_slices` (`743.3B` vs `13.71T`) -/

private def lsAddr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match s.locals.lookup (nm "arr"), s.locals.lookup (nm "i") with
  | some (.val (.word arr)), some (.val (.word i)) => some (arr + i * BitVec.ofNat 64 16)
  | _, _ => none

abbrev lsLBOrd : Nat := 1 + ituPFast + ((0 + 0) + ((0 + 0) + (0 + 0)))
abbrev lsLoopOrd : Nat := (((2 ^ 35 + 8) + 16 - 1) / 16 + 1) * (lsLBOrd + 1)
abbrev lsPOrd : Nat := 1 + bLcOrd + (1 + 2 + (lsLoopOrd + 0))

private theorem lsLB_cost_ord : Cost σ guestCtx lsLB lsLBOrd := by
  rw [e_lb, e_k]
  unfold InitECandidate.Solver.Bnm.stBody
  exact cost_decCall itu_callee_fast (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))

theorem ls_callee_ord : CalleeCost σ guestCtx (nm "rlp_list_to_slices") lsPOrd := by
  have hLoop : Cost σ guestCtx (.while lsC lsLB) lsLoopOrd := by
    obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
    have hsl : alignSlack 64 = 8 := by decide
    have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by rw [hsl]; omega
    have hstepI : Steps σ (nm "i") (· + BitVec.ofNat 64 1) lsLB := by
      have h := stepsB_sound (σ := σ) (nm "i") true lsLB (by decide_cbv)
      simpa [stepFun] using h
    have hkeepArr : Keeps σ (nm "arr") lsLB := keepsB_sound (nm "arr") lsLB (by decide_cbv)
    refine (InitECandidate.Solver.CopyS.cost_while_addrD lsAddr lo (L + alignSlack 64) 16
      (by decide) (by rw [hsl]; omega) lsLB_cost_ord (fun _ => rfl) ?_).mono ?_
    · intro t ht hc
      obtain ⟨R, I, hR, hI, hhit⟩ := lb_hits t ht hc
      have hw : lsAddr t = some (R + I * BitVec.ofNat 64 16) := by unfold lsAddr; rw [hR, hI]
      have hR' : (evaluateHOLFiniteState t lsLB).2.locals.lookup (nm "arr") = some (.val (.word R)) :=
        (hkeepArr t (by rcases hc with h | h <;> simp [LoopExit, h])).trans hR
      have hI' : (evaluateHOLFiniteState t lsLB).2.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) :=
        hstepI t I hI hc
      refine ⟨R + I * BitVec.ofNat 64 16, hw, hit_offset hdom hLs hhit, ?_⟩
      unfold lsAddr; rw [hR', hI']; dsimp only
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; simp
    · unfold lsLoopOrd
      apply Nat.mul_le_mul_right
      have hdiv : (L + alignSlack 64 + 16 - 1) / 16 ≤ (2 ^ 35 + 8 + 16 - 1) / 16 :=
        Nat.div_le_div_right (by rw [hsl]; omega)
      exact Nat.add_le_add_right hdiv 1
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ls] at h
  have : actual = lsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, e_ls]
  exact cost_decCall lc_callee_ord
    (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_dec (cost_dec (cost_seq hLoop (cost_return _)))))

/-! ## 2. `tx_scalar_item`, `tx_fixed_bytes`, `tx_list_item`, `tx_scalar_u256` (`715.4B` vs `25.84T`) -/

private def seedOrd : TblState :=
  overrideCost (overrideCost stateSound_empty_tbl
    (nm "u256_from_be") 34359738381)
    (nm "rlp_item") bRiOrd
where
  stateSound_empty_tbl : TblState := ([], [], [])

private theorem seedOrd_sound : StateSound σ guestCtx seedOrd :=
  overrideCost_sound
    (overrideCost_sound stateSound_empty
      (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)))
    ri_callee_ord

def stateOrd : TblState :=
  ThirdNamedCostReplay.replayNamed
    ["tx_scalar_item", "tx_fixed_bytes", "tx_list_item", "tx_scalar_u256"] seedOrd

theorem stateOrd_sound : StateSound σ guestCtx stateOrd :=
  ThirdNamedCostReplay.replayNamed_sound _ seedOrd_sound

abbrev bTxScalarItemOrd : Nat := bRiOrd + 1
abbrev bTxFixedBytesOrd : Nat := bRiOrd + 1
abbrev bTxListItemOrd : Nat := bRiOrd + 1
abbrev bTxScalarU256Ord : Nat := bRiOrd + 34359738384

private def outOrd : List (MlS × Nat) :=
  [(nm "tx_scalar_item", bTxScalarItemOrd),
   (nm "tx_fixed_bytes", bTxFixedBytesOrd),
   (nm "tx_list_item", bTxListItemOrd),
   (nm "tx_scalar_u256", bTxScalarU256Ord)]

private theorem outOrd_all :
    outOrd.all (fun p => stateOrd.1.lookup p.1 == some p.2) = true := by
  decide_cbv

private theorem ord_cost_of {f : MlS} {B : Nat} (hmem : (f, B) ∈ outOrd := by decide) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (stateOrd_sound (σ := σ)).1
    (beq_iff_eq.mp (List.all_eq_true.mp outOrd_all (f, B) hmem))

theorem tx_scalar_item_ord : CalleeCost σ guestCtx (nm "tx_scalar_item") bTxScalarItemOrd := ord_cost_of
theorem tx_fixed_bytes_ord : CalleeCost σ guestCtx (nm "tx_fixed_bytes") bTxFixedBytesOrd := ord_cost_of
theorem tx_list_item_ord : CalleeCost σ guestCtx (nm "tx_list_item") bTxListItemOrd := ord_cost_of
theorem tx_scalar_u256_ord : CalleeCost σ guestCtx (nm "tx_scalar_u256") bTxScalarU256Ord := ord_cost_of

#eval ("lsPOrd", lsPOrd)
#eval ("bTxScalarItemOrd", bTxScalarItemOrd)
#eval ("bTxScalarU256Ord", bTxScalarU256Ord)
#print axioms ls_callee_ord
#print axioms tx_scalar_u256_ord

end PayloadDecoder.FastRlpOrd
