import InitECandidate.Solver.Dst.Msc
import InitECandidate.Solver.MemSafe.Frames.SCGuestJL

/-!
# `increment_nonce` under `G`

`increment_nonce(addr) = a = get_account(addr); a = acct_copy(a); a.nonce += 1; modify_state_commit(addr, a)`.
The memory-safety checker (`ShardsJL.tab26`, the summary environment of `increment_nonce`) gives the
invariant at the `modify_state_commit` call, which is then priced under `G` (`msc_cost`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

def inTail : ProgHOL 64 := .seq (cD "modify_state_commit" [lv (nm "addr"), lv (nm "a")]) (.return (cw 0))
def inSt : ProgHOL 64 :=
  .store (.op .add [lv (nm "a"), cw 0]) (.op .add [.load .one (.op .add [lv (nm "a"), cw 0]), cw 1])
def inCp : ProgHOL 64 := .call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]
def inK : ProgHOL 64 := .seq inCp (.seq inSt inTail)
def inBody : ProgHOL 64 := .decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] inK

theorem code_in : guestCode (nm "increment_nonce") = some (p1, inBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_increment_nonce = (nm "increment_nonce", p1, inBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 398) (by decide)) ⟨_, rfl⟩ h

def inSig : Sig := ⟨[(.buf 20)], [], [nm "journal_n"], true⟩

def inEnv : CEnv := ⟨upg guestC Frames.incCaps, ShardsJL.tab26, inSig, Frames.incCaps⟩

def iA0 : AEnv := initEnv p1 inSig.params 0 ⟨[], []⟩

def iAvs0 : List AV := [lv (nm "addr")].map (aev inEnv.C iA0 chkFuel)

def sgIGA : Sig := (findSig inEnv iA0 (nm "get_account") iAvs0).getD inSig

theorem fs_iga : findSig inEnv iA0 (nm "get_account") iAvs0 = some sgIGA :=
  some_getD (by decide_cbv)

def iA1 : AEnv := bindRes iA0 iAvs0 sgIGA .one (nm "a")

def iA2 : AEnv := ((chk inEnv iA1 inCp).bind AOut.nrm).getD ⟨[], []⟩

theorem iA2_eq : (chk inEnv iA1 inCp).bind AOut.nrm = some iA2 := by decide_cbv

def iA3 : AEnv := ((chk inEnv iA2 inSt).bind AOut.nrm).getD ⟨[], []⟩

theorem iA3_eq : (chk inEnv iA2 inSt).bind AOut.nrm = some iA3 := by decide_cbv

theorem fe_imsc : findEnt inEnv iA3 (nm "modify_state_commit")
    ([lv (nm "addr"), lv (nm "a")].map (aev inEnv.C iA3 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by rfl

def bIN : Nat := 1 + 617135823335240190965227 + (9663676434 + (0 + ((1 + bMSC + 0) + 0)))

theorem in_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC Frames.incCaps) (hsg : a.sg = inSig) (hcp : a.caps = Frames.incCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a iA0 Γ Θ) inBody bIN := by
  have hE : inEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H inEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : inEnv.sg = a.sg := hsg.symm
  have hcE : inEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold inBody bIN
  refine costP_dc_chk ha hE hT hsg' hcE fs_iga
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := 617135823335240190965227)
      (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold inK
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := inCp) iA2_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := inSt) iA3_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold inTail
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE fe_imsc ?_ Γ Θ
  rw [hCb, hHa]; exact msc_cost

/-- **`increment_nonce` under `G`** and its summary's capabilities. -/
theorem in_cost : CondCost σ guestCtx guestC (HRd σ) (nm "increment_nonce") inSig
    (fun _ s Γ => ReqOK Frames.incCaps s Γ) bIN := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC inSig Frames.incCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "increment_nonce") = some (p1, inBody, .one) := by
    rw [guestCtx_code]; exact code_in
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) inSig Frames.incCaps vs s Γ p1') hF.hH hh p1
    (by show inSig.params.length = p1.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact in_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.in_cost
