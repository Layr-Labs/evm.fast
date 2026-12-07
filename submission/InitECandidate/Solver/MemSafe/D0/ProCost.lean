import InitECandidate.Solver.MemSafe.D0.AuthG
import InitECandidate.Solver.Dst.Me
import InitECandidate.Solver.MemSafe.Frames.ProSpec
import InitECandidate.Solver.Improvements.BlsSmallRun
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.MemSafe.Frames.StartX

/-!
# `frame_prologue` under the frame invariant

The value transfer's `move_ether` (unconditionally two `modify_state_commit` calls at the
`destroy_storage` price, `2^64` iterations) is priced under `G` (`Dst.me_cost`); `G` at the call comes
from the prologue's `KP` invariant (mirrors `pro_xfer` / `pro_move`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.D0
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

open AcceptedCostOverrideRules in
/-- The prologue's unconditional callee prices (`BlsCompactFrame`'s table without `move_ether`). -/
def prT : TblState :=
  ([(nm "run_precompile", 500000000000004398046511105), (nm "precompile_index", 18446744073709551618),
    (nm "emit_transfer_log", 824633721090), (nm "memeq", 137438953508), (nm "u256_is_zero", 0), (nm "frame_exception", 2)], [], [])

open AcceptedCostOverrideRules in
theorem prT_sound : StateSound σ guestCtx prT :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound stateSound_empty
      (CompactCostReplay.accepted (f := nm "frame_exception") (B := 2) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
    (InitECandidate.Solver.Tight.tFind_cost (f := nm "memeq") (B := 137438953508) (by decide_cbv)))
    (InitECandidate.Solver.Tight.tFind_cost (f := nm "emit_transfer_log") (B := 824633721090) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "precompile_index") (B := 18446744073709551618) (by decide_cbv)))
    BlsCompactRun.run_cost_tight

theorem prc {p : ProgHOL 64} {B : Nat} (h : CompactCostReplay.price prT p = some B) :
    Cost σ guestCtx p B := CompactCostReplay.program_cost prT_sound h

def proMemeq : ProgHOL 64 :=
  .decCall (nm "same") .one (nm "memeq") [lLoad "msg" 16, lLoad "msg" 32, cw 20]
    (.ite (.cmp .equal (lv (nm "same")) (cw 0))
      (callD (nm "emit_transfer_log") [lLoad "msg" 16, lLoad "msg" 32, lv (nm "v")]) .skip)

def proRest : ProgHOL 64 :=
  .dec (nm "ca") .one (lLoad "msg" 104) (.seq proPre (.seq .skip (.return (cw 0))))

theorem meCaps_g : ∀ c ∈ Dst.meCaps, c.g ≠ anyG →
    (c.g = nmJr ∧ c.t = tJOURNAL) ∨ (c.g = nmSk ∧ c.t = tB64) := by decide

def bXfer : Nat := max (1 + 0 + max ((1 + Dst.bME + 0) + 962072674600) 0) 0
def bPro : Nat := 0 + (bXfer + 500000018446748471756062725)

section
local notation "HJ" => (Hooks.guestHooksR (σ := σ))
local notation "gwJ" => [Hooks.gJn]
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
  {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}

/-- **The value transfer** under the frame invariant (mirrors `pro_xfer`). -/
theorem proXfer_cost (hfs : fs = (e, c) :: rest) {u0 : State σ} (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0)
    (hm : u0.locals.lookup (nm "msg") = some (.val (.word mg))) :
    Inv.CostP σ guestCtx (fun t => t = u0) proXfer bXfer := by
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  have hH := hFC.hooks
  unfold proXfer bXfer
  refine Inv.costP_ite ?_ (Inv.costP_of_cost (prc (by decide_cbv)))
  refine Inv.CostP.pre (P := fun t => t = u0) ?_ fun _ _ h => h.1
  refine costP_dec_pt fun vv _ _ => ?_
  have hu1 := kp_locals hH hu (setVarHOLFinite (nm "v") vv u0).locals
  have hm1 : (setVarHOLFinite (nm "v") vv u0).locals.lookup (nm "msg") = some (.val (.word mg)) := by
    rw [lk_set_ne _ _ (by decide)]; exact hm
  have g1 := sgOK0 (sg := (⟨[.any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  refine costP_kpDecCallT hFC hfs uz_kp uz_fp g1.1 g1.2.1 g1.2.2 (ks := []) (by simp) hu1
    (hargs_any (by simp) rfl hu1) (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (stf (by decide_cbv)) ?_
  intro vs4 callee4 hvs4 vz st4 hst4 hsh4
  have hu2 := kp_locals hH (kp_of_kpd hst4)
    (setVarHOLFinite (nm "z") vz { st4 with locals := (setVarHOLFinite (nm "v") vv u0).locals }).locals
  set u2 := setVarHOLFinite (nm "z") vz { st4 with locals := (setVarHOLFinite (nm "v") vv u0).locals }
    with hu2d
  have hm2 : u2.locals.lookup (nm "msg") = some (.val (.word mg)) := by
    rw [hu2d, lk_set_ne _ _ (by decide)]; exact hm1
  refine Inv.costP_ite ?_ (Inv.costP_of_cost (prc (by decide_cbv)))
  refine Inv.CostP.pre (P := fun t => t = u2) ?_ fun _ _ h => h.1
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (prc (p := proMemeq) (by decide_cbv)))
  have h112 : fld u2.memory e 112 = mg := hu2.2.choose_spec.choose_spec.2.2.2.2
  refine costP_kpCallC hu2 (Dst.me_cost (σ := σ)) ?_
  intro vs hvs Γ1 p1 hr hp hG hL hE
  obtain ⟨v, rfl⟩ := evs_msg3 hm2 hvs
  obtain ⟨-, hB, -, -⟩ := gp_head hfs hp hE
  have hmo : msgOf st4.memory (e, c) = mg := h112
  dsimp only at hB
  rw [hmo] at hB
  exact ⟨argsOK_me (hB 16 (by simp [msgXOffs])) (hB 32 (by simp [msgXOffs])),
    fun callee => reqOK_jrs meCaps_g ((G_locFree hH u2 _ _).mpr hG) (jrNZ_congr rfl hu2.1)⟩

/-- **`frame_prologue`'s body** under the frame invariant (mirrors `pro_body`). -/
theorem proBody_cost (hfs : fs = (e, c) :: rest)
    (hs0 : KP HJ gwJ Γ0 s0 p0 fs e (fld s0.memory e 112) s0) :
    Inv.CostP σ guestCtx (fun u => u = s0) proBody bPro := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have he0 : gword s0 nmEv = some e := by
    obtain ⟨-, Γ1, p1, -, hch, -⟩ := hs0
    exact ev_head (hfs ▸ hch)
  unfold proBody bPro
  refine Inv.costP_seq (R := fun t => t = s0) (Inv.costP_of_cost (prc (by decide_cbv))) ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG (hoareG_skip (X := guestCtx) (P := fun t => t = s0)
      (Q := fun ro t => ro = none → t = s0) fun _ _ h _ => h) s hs hp ht
    exact H hr
  refine costP_dec_pt fun vm hvm _ => ?_
  obtain ⟨rfl, -⟩ := ev_gLoad_eq he0 hvm
  have hu1 := kp_locals hH hs0 (setVarHOLFinite (nm "msg") (.val (.word (fld s0.memory e 112))) s0).locals
  have hm1 : (setVarHOLFinite (nm "msg") (.val (.word (fld s0.memory e 112))) s0).locals.lookup (nm "msg") =
      some (.val (.word (fld s0.memory e 112))) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun _ => True) (proXfer_cost hfs hu1 hm1) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (prc (p := proRest) (by decide_cbv)))

end

/-- **`frame_prologue` under `G`**, at its summary's precondition. -/
theorem pro_cost {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "frame_prologue") (sg0 [Hooks.gJn])
      (PreInvX guestC tEV tCK GP GR M) bPro := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_pro hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, -, ⟨⟨hx0, -⟩, hJ0⟩⟩ hgood
  obtain ⟨fs, hch0, hE0⟩ := hx0
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  have hk0 : KP Hooks.guestHooksR [Hooks.gJn] Γ s p fs e (fld s.memory e 112) s :=
    ⟨hJ0, Γ, p, runT_refl hG hps, hch0, hE0, le_refl _, rfl⟩
  exact proBody_cost hfs hk0 s hs rfl hgood

def bFst : Nat := (1 + bPro + 3) + 0

/-- **`frame_start` under `G`**, at its summary's precondition. -/
theorem fst_cost {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "frame_start") (sg0 [Hooks.gJn])
      (PreInvX guestC tEV tCK GP GR M) bFst := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_start hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, -, ⟨⟨hx0, hΦ⟩, hJ0⟩⟩ hgood
  refine (?_ : Inv.CostP σ guestCtx (fun u => u = s) startBody bFst) s hs rfl hgood
  unfold startBody bFst
  refine costP_dec_pt fun v1 _ _ => ?_
  refine costP_dec_pt fun v2 _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (prc (by decide_cbv)))
  refine Inv.costP_call (Bh := 3) (pro_cost (M := M)) ?_ ?_
  · rintro u - rfl vs' hvs' callee'
    obtain rfl := evs_zero hvs'
    refine ⟨Γ, p, (G_locFree hH _ _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hps,
      ⟨rfl, fun i pt w hpt _ => by simp [sg0] at hpt⟩, ⟨⟨(chainX_locFree.entry _ _).mpr ((chainX_locFree.setVar _ _ _).mpr
        ((chainX_locFree.setVar _ _ _).mpr hx0)), ?_⟩, jrNZ_congr rfl hJ0⟩⟩
    rw [phi_locFree.entry, phi_locFree.setVar, phi_locFree.setVar]; exact hΦ
  · intro _ _ _ _ h
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨-, rfl, rfl, rfl⟩ := h
    exact prc (by decide_cbv)

end InitECandidate.Solver.MemSafe.D0
