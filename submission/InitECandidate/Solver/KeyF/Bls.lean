import InitECandidate.Solver.KeyF.Fin
import InitECandidate.Solver.Bnm.BlsW
import InitECandidate.Solver.Bnm.PairX
import InitECandidate.Solver.Bnm.HitDiv

/-!
# BLS12-381 MSM / pairing, KZG and map-to-curve handlers over the `costF` table

The point loops keep their memory-domain bound (`Bnm.cost_while_dl`: each completed iteration's decoder call read
the strided chunk), but the loop bodies and the code after the loops are priced by `costF` over the final table
(`KeyF.costT`): the subgroup checks multiply by the group order with `g*_mul(…, 4)` (`n ≤ 4`, `256` doubling steps), the
field copies have literal lengths, and the Miller loop / final exponentiation have constant loop bounds.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

abbrev g2msmP : Nat := 1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (((2 ^ 35 + 8) / 288 + 2) * (105472497 + 1) + 6013751))))
abbrev g1msmP : Nat := 1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (((2 ^ 35 + 8) / 160 + 2) * (18385797 + 1) + 5963742))))
abbrev pxP : Nat := 1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (49173 + (((2 ^ 35 + 8) / 384 + 2) * (91281714 + 1) + 43538793)))))

theorem g2msmF : CalleeCost σ guestCtx (nm "bls_g2_msm_exec") g2msmP := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_bls_g2_msm_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 805) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  exact
      (cost_decCall (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv)) (cost_dec
      (cost_seq (Bnm.cost_while_hit_div (base := nm "data") (i := nm "i") (k := 288)
        (by decide) (by decide) (costT (B := 105472497) (by decide_cbv))
        (Bnm.dl_hits (d := nm "d") (base := nm "data") (i := nm "i") (K := 288) (ok := nm "ok")
          (f := nm "g2_decode") (args := [ExpHOL.var .local (nm "p")]) (Bnm.g2d_spec guestCtx_code)
          (by decide) (by decide))
        (by decide_cbv) (by decide_cbv))
      (costT (B := 6013751) (by decide_cbv))))))))

theorem g1msmF : CalleeCost σ guestCtx (nm "bls_g1_msm_exec") g1msmP := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_bls_g1_msm_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 803) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  exact
      (cost_decCall (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv)) (cost_dec
      (cost_seq (Bnm.cost_while_hit_div (base := nm "data") (i := nm "i") (k := 160)
        (by decide) (by decide) (costT (B := 18385797) (by decide_cbv))
        (Bnm.dl_hits (d := nm "d") (base := nm "data") (i := nm "i") (K := 160) (ok := nm "ok")
          (f := nm "g1_decode") (args := [ExpHOL.var .local (nm "p")]) (Bnm.g1d_spec guestCtx_code)
          (by decide) (by decide))
        (by decide_cbv) (by decide_cbv))
      (costT (B := 5963742) (by decide_cbv))))))))

theorem pxF : CalleeCost σ guestCtx (nm "bls_pairing_exec") pxP := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_bls_pairing_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 806) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  exact
      (cost_decCall (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_seq (costT (B := 49173) (by decide_cbv)) (cost_dec
      (cost_seq (Bnm.cost_while_hit_div (base := nm "data") (i := nm "i") (k := 384)
        (by decide) (by decide) (costT (B := 91281714) (by decide_cbv))
        (Bnm.dl_hits (d := nm "d") (base := nm "data") (i := nm "i") (K := 384) (ok := nm "ok")
          (f := nm "g1_decode") (args := [ExpHOL.var .local (nm "p")]) (Bnm.g1d_spec guestCtx_code)
          (by decide) (by decide))
        (by decide_cbv) (by decide_cbv))
      (costT (B := 43538793) (by decide_cbv)))))))))

#print axioms g2msmF
#print axioms g1msmF
#print axioms pxF

end InitECandidate.Solver.KeyF
