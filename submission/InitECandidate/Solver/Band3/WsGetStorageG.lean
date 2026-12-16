import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Copy.MemeqTiny

/-!
# Fast `ws_get_storage` (`wgsBFast`)

Wires the already-proven `WsShortFastG.rootPFastG` (`64,896,445,678`), the
unconditional `WsShortFastG.wgsSufBFast` (`1,002,816,199,026`) and the
32-byte `memeq` price `Copy.Tiny.tinyCopy 32 = 19` into the non-amortized
`ws_get_storage` body, with a new `CondCost` theorem using `G` for the root
call.  This is additive and leaves the old `wgsB` and its consumers unchanged.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type}

def bMemeqFast : Nat := InitECandidate.Solver.Copy.Tiny.tinyCopy 32

def wgsBFast : Nat :=
  1 + WsShortFastG.rootPFastG + (1 + bMemeqFast +
    (max 0 0 + (1 + Wit.wstB + WsShortFastG.wgsSufBFast)))

/-- `ws_get_storage`'s conditional cost with the fast root, suffix and memeq prices. -/
theorem wgs_condCost_fast
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    CondCost σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "ws_get_storage") wgsSig
      (fun _ _ _ => True) wgsBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := lookupCode_gen code_wgs hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, -, -⟩ hg
  have main : Inv.CostP σ guestCtx (PGt Types.guestC (Hooks.guestHooksR (σ := σ))
      (fun _ _ _ => True)) wgsBody wgsBFast := by
    unfold wgsBody wgsBFast
    refine costP_decCall_S hH (Aux' := fun _ _ _ => True) (PreC := WsShortFastG.WsGPre) cs_root
      (WsShortFastG.root_cost_G (σ := σ))
      (fun s _ hP _ _ callee => by
        obtain ⟨Γ, p, hG, hp, -⟩ := hP
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp⟩)
      (fun s _ Γ p _ _ _ vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ => trivial) ?_
    refine costP_decCall_S hH (Aux' := fun _ _ _ => True)
      (PreC := InitECandidate.Solver.Copy.Tiny.CopyPreM 32) cs_memeq
      (InitECandidate.Solver.Copy.Tiny.memeq_tiny (M := 32) (by decide))
      (fun s _ hP vs hvs callee => by
        obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs
        obtain ⟨v1, r2, rfl, -, h2⟩ := evs_cons_inv h1
        obtain ⟨v2, r3, rfl, hv2, h3⟩ := evs_cons_inv h2
        rw [ev_cw] at hv2; cases hv2
        rw [evs_nil] at h3; cases h3
        exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩)
      (fun s _ Γ p _ _ _ vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ => trivial) ?_
    refine costP_guard ?_
    refine Band.costP_decCall (Wit.wst_condCost (σ := σ) hGT wstSigA) ?_ (funSpec_true _) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, -⟩ := hP
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        hargs_any (by simp [wstSigA]) rfl hvs, trivial⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (WsShortFastG.wgsSuf_cost_fast (σ := σ))
  exact main s hs ⟨Γ, p, hG, hp, trivial⟩ hg

#eval ("wgsBFast", wgsBFast)

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.wgs_condCost_fast
