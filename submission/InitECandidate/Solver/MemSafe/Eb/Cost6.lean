import InitECandidate.Solver.Vbal.Outer
import InitECandidate.Solver.AddrDec.Logs
import InitECandidate.Solver.Improvements.ReceiptBloomLoopCompact
import InitECandidate.Solver.Improvements.SeventhReceipt
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.PayloadDecoder.TransactionCost
import InitECandidate.Solver.MemSafe.Eb.Cost5
import InitECandidate.Solver.MemSafe.BalCost.Main
import InitECandidate.Solver.MemSafe.Exb.CrhCost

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
def cMemzero : Nat := 137438953508
def cMemeq : Nat := 137438953508
def cKeccak : Nat := 3154393236879211233689
def cMax : Nat := 0
def cLstNew : Nat := 6
def cTrack : Nat := 0
def cVbal : Nat := InitECandidate.Solver.Vbal.vbPrice2
def cLogsBloom : Nat := ReceiptBloomLoopCompact.price
def cCrh : Nat := Exb.requestsHashPrice
def cBbl : Nat := 346864931531106738397344487835013259284
def cBalInit : Nat := 42
def cSft : Nat := 107
def cDecTx : Nat := 7009215101083834442914760095

theorem cc_cAlloc : CalleeCost σ guestCtx (nm "alloc") cAlloc := Wire.calleeCost_guest (by rfl)
theorem cc_cMemzero : CalleeCost σ guestCtx (nm "memzero") cMemzero :=
  InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_cMemeq : CalleeCost σ guestCtx (nm "memeq") cMemeq :=
  InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_cKeccak : CalleeCost σ guestCtx (nm "keccak256") cKeccak :=
  InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_cMax : CalleeCost σ guestCtx (nm "max") cMax := Wire.calleeCost_guest (by rfl)
theorem cc_cLstNew : CalleeCost σ guestCtx (nm "lst_new") cLstNew := Wire.calleeCost_guest (by rfl)
theorem cc_cTrack : CalleeCost σ guestCtx (nm "track_ancestor_access") cTrack := Wire.calleeCost_guest (by rfl)
theorem cc_cVbal : CalleeCost σ guestCtx (nm "validate_block_access_list_gas_limit") cVbal :=
  InitECandidate.Solver.Vbal.vb_cost2
theorem cc_cLogsBloom : CalleeCost σ guestCtx (nm "logs_bloom") cLogsBloom :=
  ReceiptBloomLoopCompact.callee_cost
theorem cc_cCrh : CalleeCost σ guestCtx (nm "compute_requests_hash") cCrh :=
  Exb.requestsHash_cost
theorem cc_cBbl : CalleeCost σ guestCtx (nm "build_block_access_list_rlp") 1804909045353169020656890361888606632600169938960154361865870097135842364348562771478388845869804237 := Wire.calleeCost_guest (by rfl)
theorem cc_cBalInit : CalleeCost σ guestCtx (nm "bal_init") cBalInit := Wire.calleeCost_guest (by rfl)
theorem cc_cSft : CalleeCost σ guestCtx (nm "state_fresh_tx") cSft := Wire.calleeCost_guest (by rfl)
theorem cc_cDecTx : CalleeCost σ guestCtx (nm "decode_transaction") cDecTx := PayloadDecoder.transactionCost

end InitECandidate.Solver.MemSafe.Eb

namespace InitECandidate.Solver.MemSafe.Eb
 theorem cc_cBbl_cond {σ : Type} : InitECandidate.Solver.Spec.Inv.CalleeCostP σ
     InitECandidate.Solver.SourceCost.guestCtx (InitECandidate.Solver.Spec.nm "build_block_access_list_rlp")
     InitECandidate.Solver.MemSafe.BalCost.Main.mainPre cBbl :=
   (InitECandidate.Solver.MemSafe.BalCost.Main.callee_cost).mono (by decide +kernel)
end InitECandidate.Solver.MemSafe.Eb

#print axioms InitECandidate.Solver.MemSafe.Eb.cc_cLogsBloom
