import InitECandidate.Solver.Vbal.Fast
import InitECandidate.Solver.AddrDec.LogsFast
import InitECandidate.Solver.Improvements.SeventhReceipt
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.PayloadDecoder.TransactionCost
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.MemSafe.Eb.Cost5
import InitECandidate.Solver.MemSafe.BalCost.Main
import InitECandidate.Solver.MemSafe.CrhSmall

/-!
# `execute_block`: the cost walk, part 6 (the unconditional table bounds)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

def cAlloc : Nat := 2
def cMemzero : Nat := 9663676429
def cMemeq : Nat := 9663676429
def cKeccak : Nat := InitECandidate.Solver.Tight.KeccakFast.bKeccakFast
def cMax : Nat := 0
def cLstNew : Nat := 6
def cTrack : Nat := 0
def cVbal : Nat := InitECandidate.Solver.Vbal.Fast.vbPriceFast
def cLogsBloom : Nat := InitECandidate.Solver.AddrDec.LogsFast.bloomPrice5
def cCrh : Nat := InitECandidate.Solver.MemSafe.CrhSmall.crhSmallB
def cBbl : Nat := InitECandidate.Solver.MemSafe.BalCost.Main.mainBound
def cBalInit : Nat := 42
def cSft : Nat := 107
def cDecTx : Nat := PayloadDecoder.transactionPrice

theorem cc_cAlloc : CalleeCost σ guestCtx (nm "alloc") cAlloc := Wire.calleeCost_guest (by rfl)
theorem cc_cMemzero : CalleeCost σ guestCtx (nm "memzero") cMemzero := by
  unfold cMemzero
  rw [← InitECandidate.Solver.CopyS.copyPriceT_eq]
  exact InitECandidate.Solver.CopyS.memzero_costT
theorem cc_cMemeq : CalleeCost σ guestCtx (nm "memeq") cMemeq := by
  unfold cMemeq
  rw [← InitECandidate.Solver.CopyS.copyPriceT_eq]
  exact InitECandidate.Solver.CopyS.memeq_costT
theorem cc_cKeccak : CalleeCost σ guestCtx (nm "keccak256") cKeccak :=
  InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast
theorem cc_cMax : CalleeCost σ guestCtx (nm "max") cMax := Wire.calleeCost_guest (by rfl)
theorem cc_cLstNew : CalleeCost σ guestCtx (nm "lst_new") cLstNew := Wire.calleeCost_guest (by rfl)
theorem cc_cTrack : CalleeCost σ guestCtx (nm "track_ancestor_access") cTrack := Wire.calleeCost_guest (by rfl)
theorem cc_cVbal : CalleeCost σ guestCtx (nm "validate_block_access_list_gas_limit") cVbal :=
  InitECandidate.Solver.Vbal.Fast.vb_cost_fast
theorem cc_cLogsBloom : CalleeCost σ guestCtx (nm "logs_bloom") cLogsBloom := InitECandidate.Solver.AddrDec.LogsFast.bloom_cost5
theorem cc_cCrh : CalleeCost σ guestCtx (nm "compute_requests_hash") 1361129472754356256537303467339758436532 :=
  InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_cBbl : CalleeCost σ guestCtx (nm "build_block_access_list_rlp") 1804909045353169020656890361888606632600169938960154361865870097135842364348562771478388845869804237 := Wire.calleeCost_guest (by rfl)
theorem cc_cBalInit : CalleeCost σ guestCtx (nm "bal_init") cBalInit := Wire.calleeCost_guest (by rfl)
theorem cc_cSft : CalleeCost σ guestCtx (nm "state_fresh_tx") cSft := Wire.calleeCost_guest (by rfl)
theorem cc_cDecTx : CalleeCost σ guestCtx (nm "decode_transaction") cDecTx := PayloadDecoder.transactionCost

end InitECandidate.Solver.MemSafe.Eb

namespace InitECandidate.Solver.MemSafe.Eb
 theorem cc_cBbl_cond {σ : Type} : InitECandidate.Solver.Spec.Inv.CalleeCostP σ
     InitECandidate.Solver.SourceCost.guestCtx (InitECandidate.Solver.Spec.nm "build_block_access_list_rlp")
     InitECandidate.Solver.MemSafe.BalCost.Main.mainPre cBbl :=
   InitECandidate.Solver.MemSafe.BalCost.Main.callee_cost
end InitECandidate.Solver.MemSafe.Eb

#print axioms InitECandidate.Solver.MemSafe.Eb.cc_cLogsBloom
