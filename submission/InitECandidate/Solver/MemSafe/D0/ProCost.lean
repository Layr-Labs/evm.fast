import InitECandidate.Solver.MemSafe.D0.AuthG
import InitECandidate.Solver.Dst.Me
import InitECandidate.Solver.MemSafe.Frames.ProSpec
import InitECandidate.Solver.Improvements.BlsSmallRun
import InitECandidate.Solver.Improvements.FastPrimitives
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.MemSafe.Frames.StartX
import InitECandidate.Solver.Improvements.RunG
import InitECandidate.Solver.MemSafe.Calls.All
import InitECandidate.Solver.MemSafe.Frames.ProJL
import InitECandidate.Solver.MemSafe.Frames.GkMemJL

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
  ([(nm "run_precompile", 236372082595750104), (nm "precompile_index", 20),
    (nm "emit_transfer_log", 57982058616), (nm "memeq", 9663676429), (nm "u256_is_zero", 0), (nm "frame_exception", 2)], [], [])

open AcceptedCostOverrideRules in
theorem prT_sound : StateSound σ guestCtx prT :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound stateSound_empty
      (CompactCostReplay.accepted (f := nm "frame_exception") (B := 2) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
    InitECandidate.Solver.Improvements.FastPrimitives.precompile_index_cost_fast)
    BlsCompactRun.run_cost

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

def bXfer : Nat := max (1 + 0 + max ((1 + Dst.bME + 0) + 67645735047) 0) 0

/-! ## `proRest` with the running message's `MSG_DATA_N < 2^32`

`run_precompile` is priced by `BlsCompactRun.run_costG` (the pairing check bounded by
`MSG_DATA_N / 192 < 2^32 / 192`), at `PG` (a fact about the memory and the `ev` global). -/

open InitECandidate.Solver.Pair.GasPp (PG)

theorem pg_congr {s t : State σ} (hm : t.memory = s.memory)
    (hg : t.globals.lookup nmEv = s.globals.lookup nmEv) (h : PG s) : PG t := by
  obtain ⟨E, hE, hn, hgas⟩ := h
  refine ⟨E, ?_, by rw [hm]; exact hn, by rw [hm]; exact hgas⟩
  unfold gword at hE ⊢
  rw [hg]; exact hE

def piFns : EntryList :=
  [fnEntry Guest.Software.guestFn_precompile_index, fnEntry Guest.Software.guestFn_is_zero_bytes]

theorem piFns_valid : ∀ e ∈ piFns, guestCode e.1 = some e.2 := by
  intro e he
  simp only [piFns, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 822) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩

theorem pi_mw : FunSpec σ guestCtx (nm "precompile_index") (fun _ s _ t => t.memory = s.memory) :=
  funSpec_mw (by rw [guestCtx_code]; exact closed_of_entries (chk := mwFreeB) piFns_valid (by decide_cbv))
    (by decide_cbv)

theorem pi_gw : FunSpec σ guestCtx (nm "precompile_index")
    (fun _ s _ t => t.globals.lookup nmEv = s.globals.lookup nmEv) :=
  funSpec_gw (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB nmEv) piFns_valid (by decide_cbv))
    (by decide_cbv)

def bRestG : Nat := 253197987549308

theorem proPre_costG : Inv.CostP σ guestCtx (fun u => PG u) proPre
    (max (1 + InitECandidate.Solver.Improvements.FastPrimitives.precompileIndexPFast +
      max (max (1 + BlsCompactRun.runB + 0) 0 + 0) 0) 0) := by
  unfold proPre
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
    InitECandidate.Solver.Improvements.FastPrimitives.precompile_index_cost_fast)
    (fun _ _ _ _ _ _ => trivial) (pi_mw.and pi_gw) ?_
  intro s _ hs vs _ callee v st ⟨hm, hg⟩ _ _
  refine Inv.CostP.pre (P := fun u => PG u) ?_ fun t _ ht => ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    exact Inv.costP_callD BlsCompactRun.run_costG (fun u _ hu _ _ _ => hu.1.1)
  · subst ht
    exact pg_congr (s := s) hm hg hs.1

theorem proRest_costG : Inv.CostP σ guestCtx (fun u => PG u) proRest bRestG := by
  unfold proRest
  refine Inv.costP_dec fun s _ hs v _ _ => ?_
  refine Inv.CostP.pre (P := fun u => PG u) ?_ fun t _ ht => by subst ht; exact hs
  refine (Inv.costP_seq (R := fun _ => True) proPre_costG (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq cost_skip (cost_return _)))).mono ?_
  unfold bRestG BlsCompactRun.runB BlsCompactRun.handlerBoundG
    InitECandidate.Solver.Improvements.FastPrimitives.precompileIndexPFast
  omega

def bPro : Nat := 0 + (bXfer + bRestG)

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

/-- At a `KP` state with `Phi s0 ≤ MCap`, the running message has `MSG_DATA_N < 2^32` and `EV_GAS_LEFT ≤ MCap`. -/
theorem pg_of_kp (hfs : fs = (e, c) :: rest) (hΦ0 : Phi s0 ≤ InitECandidate.Solver.Pair.GasPp.MCap)
    {u : State σ} (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u) :
    PG u := by
  obtain ⟨-, Γ1, p1, hrun, hch, hE, hΦu, -⟩ := hu
  have hG := hrun.2.2.2.2.2.1
  have hp := hrun.2.1
  obtain ⟨o, ⟨-, -, hob⟩, hoe⟩ := evRun_of_chainL (hfs ▸ hch)
  obtain ⟨⟨Mo, hMo, hMb, hMt, hsz⟩, -⟩ := gp_head hfs hp hE
  obtain ⟨q, hq, hord, hL, hFl, -⟩ := hG
  have hgas := gas_le_phi (hfs ▸ hch)
  refine ⟨e, by rw [← hoe]; exact hob, ?_, by omega⟩
  have h12 := hFl Mo hMo 12 (by unfold Obj.HasSlot; omega)
  have hb : (guestC.ty Mo.ty).slot 12 = .bnd := by
    rcases hMt with h | h <;> rw [h]
    · exact Types.msg_dataN_bnd.1
    · exact Types.msg_dataN_bnd.2
  rw [hb] at h12
  have hmb : Mo.base = fld u.memory e 112 := hMb
  rw [← hmb]
  exact h12

/-- **`frame_prologue`'s body** under the frame invariant (mirrors `pro_body`). -/
theorem proBody_cost (hfs : fs = (e, c) :: rest) (hΦ0 : Phi s0 ≤ InitECandidate.Solver.Pair.GasPp.MCap)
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
  refine Inv.costP_seq (R := fun u => PG u) (proXfer_cost hfs hu1 hm1) ?_ proRest_costG
  intro s hs hp ht hr
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  have H := Frames.hoare_of_hoareG (pro_xfer hFC (Frames.proCallees_guestR Calls.preHyps_guestR)
    hfs hu1 hm1) s hs hp ht
  rcases H with ⟨-, hk, -⟩ | ⟨h0, -⟩
  · exact pg_of_kp hfs hΦ0 hk
  · exact absurd hr h0

end

/-- **`frame_prologue` under `G`**, at its summary's precondition (`M ≤ MCap`). -/
theorem pro_cost {M : Nat} (hM : M ≤ InitECandidate.Solver.Pair.GasPp.MCap) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "frame_prologue") (sg0 [Hooks.gJn])
      (PreInvX guestC tEV tCK GP GR M) bPro := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_pro hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, -, ⟨⟨hx0, hΦ⟩, hJ0⟩⟩ hgood
  obtain ⟨fs, hch0, hE0⟩ := hx0
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  have hk0 : KP Hooks.guestHooksR [Hooks.gJn] Γ s p fs e (fld s.memory e 112) s :=
    ⟨hJ0, Γ, p, runT_refl hG hps, hch0, hE0, le_refl _, rfl⟩
  exact proBody_cost hfs (le_trans hΦ hM) hk0 s hs rfl hgood

def bFst : Nat := (1 + bPro + 3) + 0

/-- **`frame_start` under `G`**, at its summary's precondition (`M ≤ MCap`). -/
theorem fst_cost {M : Nat} (hM : M ≤ InitECandidate.Solver.Pair.GasPp.MCap) :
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
  refine Inv.costP_call (Bh := 3) (pro_cost (M := M) hM) ?_ ?_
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
