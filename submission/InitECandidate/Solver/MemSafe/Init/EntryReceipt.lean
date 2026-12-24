import InitECandidate.Solver.MemSafe.Init.Main14
import InitECandidate.Solver.MemSafe.Init.FoldV

/-!
# A numeric handoff to the baseline compiler

Truemachinery. The intermediate arithmetic from log2_val through t_ra
is adapted from BoltonBailey, public evm.fast revision 1f1ad4f5,
PanDirect/GuestInstance.lean (Apache-2.0). Keep the unfolded term until
the cost of the verifier is numeric. Neither the direct compiler nor its
ROM is part of this proof.
-/
namespace InitECandidate.Solver.EntryReceipt

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Pancake.PanLang
open Flapjack.Basis.Pure.MlString
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.MemSafe.Init
open InitECandidate.Solver.MemSafe.Types

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

section SourceArithmetic
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Eb

private theorem log2_val (n k : Nat) (h1 : 2 ^ k ≤ n) (h2 : n < 2 ^ (k + 1)) : Nat.log2 n = k := by
  rw [Nat.log2_eq_iff (by omega)]; exact ⟨h1, h2⟩

private theorem wcap_7864319 : InitECandidate.Solver.Tight2.WCapN 7864319 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 7864319 22 (by decide) (by decide)]
private theorem wcap_6291456 : InitECandidate.Solver.Tight2.WCapN 6291456 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 6291456 22 (by decide) (by decide)]
private theorem wcap_10485760 : InitECandidate.Solver.Tight2.WCapN 10485760 = 25 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 10485760 23 (by decide) (by decide)]
private theorem wcap_15728640 : InitECandidate.Solver.Tight2.WCapN 15728640 = 25 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 15728640 23 (by decide) (by decide)]
private theorem wcap_8255232 : InitECandidate.Solver.Tight2.WCapN 8255232 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 8255232 22 (by decide) (by decide)]
private theorem wcapE_24 : InitECandidate.Solver.SortAddr.FastE.WCap 24 = 32 := by
  unfold InitECandidate.Solver.SortAddr.FastE.WCap
  rw [log2_val (InitECandidate.Solver.SortAddr.FastE.QSE 24) 30 (by decide) (by decide)]

private theorem t_be : InitECandidate.Solver.Tight2.balEncodePriceG = 518037267078190451 := by
  unfold InitECandidate.Solver.Tight2.balEncodePriceG InitECandidate.Solver.Tight2.sortedKeys32PriceG
    InitECandidate.Solver.Tight2.storSecPriceG InitECandidate.Solver.Tight2.slotBodyPriceG
    InitECandidate.Solver.Tight2.keysSecPriceG InitECandidate.Solver.Tight2.balTailPriceG
    InitECandidate.Solver.Tight2.listSecPriceG InitECandidate.Solver.Tight2.sortPriceN
    InitECandidate.Solver.Tight2.BSortN InitECandidate.Solver.Tight2.BWidthN
  rw [wcap_7864319, wcap_6291456, wcap_10485760, wcap_15728640, wcap_8255232]
  decide +kernel

private theorem t_hp : InitECandidate.Solver.Tight2.hpPotMaxPure = 161147154847188280934400 := by
  unfold InitECandidate.Solver.Tight2.hpPotMaxPure InitECandidate.Solver.Tight2.hpU_pure
  decide_cbv

private theorem t_bbl : cBbl = 1018604690825433911209688 := by
  unfold cBbl InitECandidate.Solver.MemSafe.BalCost.Main.mainBound InitECandidate.Solver.Tight2.phase2BoundFast
    FourthEncoderTypedPhase2.phase2Bound FourthEncoderTypedSuffix.afterKeysBound FourthEncoderTypedSuffix.cBound
    InitECandidate.Solver.SortAddr.FastE.sortPriceE InitECandidate.Solver.SortAddr.FastE.BSortE
    InitECandidate.Solver.SortAddr.FastE.BWidthE
  rw [t_be, wcapE_24, FourthEncoderPhase2Prices.sizePrice, FourthEncoderPhase2Prices.allocPrice,
    FourthEncoderPhase2Prices.tailPrice]
  decide +kernel

private theorem t_eb_def (a b c d e f : Nat) :
    bExecBlock a b c d e f =
    bHeadAll (1 + cBalInit + 0 +
      bMid a (InitECandidate.Solver.Tight2.hpPotMaxPure + (8940 * (bLB b + 1) + bLB b) +
        (0 + (0 + (1 + c + 0 + (0 + (1 + d + 0 + (0 + (1 + cBbl + bTM e f))))))))) := rfl

private theorem t_eb_arith :
    bHeadAll
      (1 + cBalInit + 0 +
        bMid Puc.bPucLit
          (161147154847188280934400 + (8940 * (bLB PtC.bPtLit + 1) + bLB PtC.bPtLit) +
            (0 +
              (0 +
                (1 + 145766966122160730546479 + 0 +
                  (0 +
                    (1 + (2122353248952208571009444 + 4 * Puc.bPucLit) + 0 +
                      (0 + (1 + 1018604690825433911209688 + bTM Plug.bCsrL Plug.bBmiL))))))))) =
    255651405805030032747127871 := by
  decide +kernel

private theorem t_eb :
    bExecBlock Puc.bPucLit PtC.bPtLit Wg.bWd (Wg.bGpr (Wg.bCsr Puc.bPucLit)) Plug.bCsrL Plug.bBmiL =
    255651405805030032747127871 := by
  rw [t_eb_def, Wg.bWd_eq, Wg.bGpr_bCsr_eq, t_hp, t_bbl]
  exact t_eb_arith

private theorem t_si : Sp.bSi = 19902516287990283 := by decide +kernel
private theorem t_ph : Sp.bPh Plug.bBmiL = 13386346777821813677584 := by decide +kernel
private theorem t_ra :
    Att.bRunAttempt 19902516287990283 13386346777821813677584 255651405805030032747127871 =
    256555764316337823155432853 := by decide_cbv

/-- Fold the verifier first so the main proof never expands the large sort bound. -/
private theorem verifierTicks_eq :
    (1 + ((1 + Att.bRunAttempt Sp.bSi (Sp.bPh Plug.bBmiL)
        (bExecBlock Puc.bPucLit PtC.bPtLit Wg.bWd (Wg.bGpr (Wg.bCsr Puc.bPucLit)) Plug.bCsrL Plug.bBmiL) + (0 + 0) + 0) + 6) +
        (0 + 0) + 0) = 256555764316337823155432861 := by
  rw [t_eb, t_si, t_ph, t_ra] <;> decide +kernel

/-- Preserve the precondition and the very same conditional cost judgment. -/
theorem atPrice :
    CondCost Guest.HostMemory guestCtx guestC (HR Guest.HostMemory) (nm "verify_stateless_new_payload") Band.sgSi VerPre
      256555764316337823155432861 := by
  rw [← verifierTicks_eq]
  exact verify_costP_closed

end SourceArithmetic
end InitECandidate.Solver.EntryReceipt
