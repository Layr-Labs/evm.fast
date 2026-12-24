import InitECandidate.Solver.Improvements.SeventhReceipt
import InitECandidate.Solver.TxAl.Replay
import InitECandidate.Solver.TxAl.RecoverFast
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.AddrDec.Receipt
import InitECandidate.Solver.Bloom.Rcpt
import InitECandidate.Solver.Tight2.TxAccessLinear
import InitECandidate.Solver.Tight2.EncodeLogsFast
import InitECandidate.Solver.Tight2.Band6Tight
import InitECandidate.Solver.Divm.BlobFast
import InitECandidate.Solver.Divm.Check2
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Tight2.MiscFast
import InitECandidate.Solver.MemSafe.PtC.K1
import InitECandidate.Solver.MemSafe.Entry2.Final
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.MemSafe.Wg.CostWd
import InitECandidate.Solver.Dst.Inc
import InitECandidate.Solver.Dst.Sab
import InitECandidate.Solver.MemSafe.PtC.LogPushLoop

/-!
# PtC: the cost kit, part 2 (the structural bound `cbd`)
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

/-- The bound of `process_message_call` at `M = 2^24 + 2` (Stage 4 pure-heap amortized weighted). -/
def bPmc : Nat := 1074168549316716122045

/-- The bound of a callee: the table, else the two conditional callees of `process_transaction`. -/
def tbl (f : MlS) : Nat :=
  match Shards.finalState.1.lookup f with
  | some B => if f = nm "encode_receipt" then InitECandidate.Solver.Tight2.rcptPriceFast
      else if f = nm "recover_sender_with_chain_id" then InitECandidate.Solver.Tight2.recoverSenderFastPrice
      else if f = nm "encode_transaction" then InitECandidate.Solver.Tight2.encodeTxFastPrice
      else if f = nm "check_transaction" then InitECandidate.Solver.Divm.checkPrice6
      else if f = nm "calculate_blob_gas_price" then InitECandidate.Solver.Divm.BlobFast.bCalcBlobFast
      else if f = nm "increment_nonce" then InitECandidate.Solver.Dst.bIN
      else if f = nm "set_account_balance" then InitECandidate.Solver.Dst.bSAB
      else if f = nm "create_ether" then InitECandidate.Solver.Dst.bCE
      else if f = nm "get_account" then InitECandidate.Solver.Band3.GetAcctFast.pGetAcct
      else if f = nm "keccak256" then InitECandidate.Solver.Tight.KeccakFast.bKeccakFast
      else if f = nm "compute_contract_address" then InitECandidate.Solver.Tight2.ccaPriceFast
      else if f = nm "udiv_small5" then InitECandidate.Solver.Tight2.udivSmall5PriceFast
      else match InitECandidate.Solver.Walk.hFind23 f with
        | some B' => B'
        | none => B
  | none => if f = nm "process_message_call" then bPmc else if f = nm "incorporate_tx_into_block" then InitECandidate.Solver.Tight2.bIncTight else 0

/-- Unconditional analyzer price of the account-deletion loop body, certified in `DelLoop`. -/
def deletionBodyPrice : Nat := 5907723687924

/-- The deletion table's typed count bounds the number of iterations. -/
def deletionLoopPrice : Nat := 33020928 * (deletionBodyPrice + 1)

/-- Identify the deletion loop guard in the transaction spine. The cost walk
    establishes its conditional price at the typed load of `dcap`. -/
private def deletionGuard : ExpHOL 64 → Bool
  | .cmp .less (.var .local i) (.var .local cap) => i == nm "i" && cap == nm "dcap"
  | _ => false

/-- The access-list key copy loop body, certified in `AlLoop` (inner loop bounded by the memory domain with stride 52). -/
def alBodyPrice : Nat := ((2 ^ 35 + 8) / 52 + 2) * (32778 + 1) + 0

def alLoopPrice : Nat := 5162220 * (32778 + 1) + 10485760

/-- Identify the access-list key copy loop (`while i < nal { var acc2 = …; … }`). -/
private def alLoopGuard : ExpHOL 64 → ProgHOL 64 → Bool
  | .cmp .less (.var .local i) (.var .local cap), .dec a _ _ _ => i == nm "i" && cap == nm "nal" && a == nm "acc2"
  | _, _ => false

/-- Warm-up loop body price (`htab_set(...) ; i = i + 1`), certified in `WarmLoops`. -/
def warmBodyPrice : Nat := 180388626655
def warmPreLoopPrice : Nat := 18 * (warmBodyPrice + 1)
def warmAddrLoopPrice : Nat := 10485761 * (warmBodyPrice + 1)
def warmKeyLoopPrice : Nat := 51622202 * (warmBodyPrice + 1)

private def warmPreGuard : ExpHOL 64 → Bool
  | .cmp .less (.var .local i) (.const w) => i == nm "i" && w == BitVec.ofNat 64 18
  | _ => false

private def warmAddrGuard : ExpHOL 64 → Bool
  | .cmp .less (.var .local i) (.op .add [.var .local nal, .const w]) =>
      i == nm "i" && nal == nm "nal" && w == BitVec.ofNat 64 1
  | _ => false

private def warmKeyGuard : ExpHOL 64 → Bool
  | .cmp .less (.var .local i) (.var .local nkeys) => i == nm "i" && nkeys == nm "nkeys"
  | _ => false

private def logPushGuard : ExpHOL 64 → ProgHOL 64 → Bool
  | .cmp .less (.var .local i) (.var .local nl), .decCall slot _ _ _ _ =>
      i == nm "i" && nl == nm "nl" && slot == nm "slot"
  | _, _ => false

/-- The structural bound of a program of the spine (binders, sequences, branches, calls); leaves by the analyzer. -/
def cbd : ProgHOL 64 → Nat
  | .seq a b => cbd a + cbd b
  | .ite _ a b => max (cbd a) (cbd b)
  | .dec _ _ _ b => cbd b
  | .decCall _ _ f _ k => 1 + tbl f + cbd k
  | .call none f _ => 1 + tbl f + 0
  | .call (some (_, none)) f _ => 1 + tbl f + 0
  | .while c body => if deletionGuard c then deletionLoopPrice else
      if alLoopGuard c body then alLoopPrice else
      if warmPreGuard c then warmPreLoopPrice else
      if warmAddrGuard c then warmAddrLoopPrice else
      if warmKeyGuard c then warmKeyLoopPrice else
      if logPushGuard c body then logPushLoopPrice else
      (InitECandidate.Solver.Walk.costFinH23 (.while c body)).getD 0
  | p => (Wg.costFin p).getD 0

theorem cbdDeletionLoop : cbd ptS178 = deletionLoopPrice := rfl

theorem cbdAlLoop : cbd ptS61 = alLoopPrice := rfl

theorem cbdWarmPre : cbd ptS95 = warmPreLoopPrice := rfl

theorem cbdWarmAddr : cbd ptS98 = warmAddrLoopPrice := rfl

theorem cbdWarmKey : cbd ptS103 = warmKeyLoopPrice := rfl

theorem cbdLogPush : cbd ptS157 = logPushLoopPrice := rfl

end InitECandidate.Solver.MemSafe.PtC
