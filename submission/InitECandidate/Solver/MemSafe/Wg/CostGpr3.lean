import InitECandidate.Solver.MemSafe.Wg.CostGpr2
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.AddrDec.Rule
import InitECandidate.Solver.MemSafe.Wg.Edd

/-!
# Wg: the cost of `process_general_purpose_requests` (`HypGprCost`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Eb

variable {σ : Type}

/-- One log of the inner loop, after its strided load (`Edd.lean`: `extract_deposit_data` with the
memory-domain price of `is_zero_bytes`). -/
abbrev bG16 : Nat := 1477468750256

theorem cost_g16 : Cost σ guestCtx gprS16 bG16 := cost_g16E

/-- The log loop `while j < nl { var log = lds 1 (lp + j * 8); ... }` loads a strided mapped word in
every completed iteration (`AddrDec.cost_while_ld`). -/
theorem cost_g14 : Cost σ guestCtx gprS14 ((2 ^ 35 + 9) * (bG16 + 1)) := by
  unfold gprS14 gprS15
  exact InitECandidate.Solver.AddrDec.cost_while_ld (x := nm "log") (base := nm "lp") (i := nm "j") (k := 8)
    (by decide) (by decide) (cost_dec cost_g16) (by decide_cbv) (by decide_cbv)

/-- The bound of the two nested loops (`gprS8`): the receipt loop has the same strided-load shape. -/
abbrev bGprLoop : Nat := (2 ^ 35 + 9) * (((2 ^ 35 + 9) * (bG16 + 1) + 0) + 1)

theorem g9_steps : stepsB (nm "i") true gprS9 = true := by decide_cbv
theorem g9_keeps : keepsB (nm "rp") gprS9 = true := by decide_cbv

theorem cost_g10 : Cost σ guestCtx gprS10 ((2 ^ 35 + 9) * (bG16 + 1) + 0) := by
  unfold gprS10 gprS11 gprS12 gprS13
  exact cost_dec (cost_dec (cost_dec (cost_seq cost_g14 (cost_assign _ _ _))))

theorem cost_gprS8 : Cost σ guestCtx gprS8 ((2 ^ 35 + 9) * (((2 ^ 35 + 9) * (bG16 + 1) + 0) + 1)) :=
  InitECandidate.Solver.AddrDec.cost_while_ld (c := .cmp .less (lv (nm "i")) (lv (nm "nr")))
    (x := nm "logs") (base := nm "rp") (i := nm "i") (k := 8) (rest := gprS10)
    (by decide) (by decide) (cost_dec cost_g10) g9_steps g9_keeps

/-- The cost of the four system calls and their appends. -/
def bGprTail (Bcsr : Nat) : Nat :=
  (1 + Bcsr + (bApp + (1 + Bcsr + (bApp + (1 + Bcsr + (bApp + (1 + Bcsr + (bApp + 0))))))))

/-- The cost bound of `process_general_purpose_requests`, in the bound `Bcsr` of `process_checked_system_transaction`. -/
def bGpr (Bcsr : Nat) : Nat := 1 + cAlloc + (bGprLoop + (bApp + bGprTail Bcsr))

section cg3
variable {E : EbE σ}

theorem cw_gp_tail {Bcsr : Nat} {Eo : Env} {bo0 rq0 a1 a2 a3 a4 bs ba bk bi bs2 sk : BitVec 64}
    (hK : HypKeepG σ) (hE0 : ∀ o ∈ E.Γ0, KeepTy o.ty)
    (hCsr : CallR (σ := σ) (nm "process_checked_system_transaction") CsrPreW (fun _ _ _ _ => False) CsrQW)
    (hCsrC : HypCsrCostW σ Bcsr)
    (hgw : gword E.s0 (nm "bo") = some bo0) (hrq : rd E.s0.memory (bo0 + BitVec.ofNat 64 56) = rq0)
    (ho1 : Eo (nm "o1") = none) (ho2 : Eo (nm "o2") = none) (ho3 : Eo (nm "o3") = none) (ho4 : Eo (nm "o4") = none) :
    CW (TQ E Eo (GS E.Γ0 E.s0 bo0 rq0 a1 a2 a3 a4 bs ba bk bi bs2 sk) bo0 1) gprS30 (bGprTail Bcsr)
      (RetR E (GprD E.s0) (GprRm bo0)) := by
  have hLI := retR_locIns E (GprD E.s0) (GprRm bo0)
  have hb : ∀ f, GS E.Γ0 E.s0 bo0 rq0 a1 a2 a3 a4 bs ba bk bi bs2 sk f → GS E.Γ0 E.s0 bo0 rq0 a1 a2 a3 a4 bs ba bk bi bs2 sk f :=
    fun f h => h
  unfold gprS30 gprS31 gprS32
  refine cw_gp_csr_app (o := nm "o1") (X := nm "withdrawal_request_address") (aX := a1) (t := 1) (m := 1) hK hE0 hCsr hCsrC
    (by omega) hgw hrq hb gs_avoid gs_tidy gs_safe gs_bal (by simp [GS]) (locIns_resIns hLI _) (fun out1 => ?_)
  unfold gprS33 gprS34 gprS35
  refine cw_gp_csr_app (o := nm "o2") (X := nm "consolidation_request_address") (aX := a2) (t := 2) (m := 2) hK hE0 hCsr hCsrC
    (by omega) hgw hrq hb gs_avoid gs_tidy gs_safe gs_bal (by simp [GS]) (locIns_resIns hLI _) (fun out2 => ?_)
  unfold gprS36 gprS37 gprS38
  refine cw_gp_csr_app (o := nm "o3") (X := nm "builder_deposit_address") (aX := a3) (t := 3) (m := 3) hK hE0 hCsr hCsrC
    (by omega) hgw hrq hb gs_avoid gs_tidy gs_safe gs_bal (by simp [GS]) (locIns_resIns hLI _) (fun out3 => ?_)
  unfold gprS39 gprS40 gprS41
  refine cw_gp_csr_app (o := nm "o4") (X := nm "builder_exit_address") (aX := a4) (t := 4) (m := 4) hK hE0 hCsr hCsrC
    (by omega) hgw hrq hb gs_avoid gs_tidy gs_safe gs_bal (by simp [GS]) (locIns_resIns hLI _) (fun out4 => ?_)
  exact cw_leaf (cost_return _) (gp_ret (fun f hf => Or.inl hf))

end cg3

end InitECandidate.Solver.MemSafe.Wg
