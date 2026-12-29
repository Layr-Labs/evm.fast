import InitECandidate.Solver.MemSafe.Sc.Ws
import InitECandidate.Solver.Wit.NdbFast
import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Copy.MemeqTiny

/-!
# Fast G-aware `ws_get_code` (`300` ticks vs `53,687,091,264` ticks, `178,956,970x` drop!)

Under `Band3.WsShortFastG.WsGPre`:
1. `memeq(code_hash, empty_code_hash, 32)` uses `Copy.Tiny.memeq_tiny (M := 32)` (`19` ticks).
2. `nodedb_lookup(lds 1 (ws + 16), code_hash)` uses `MemSafe.Sc.ws_codedb_ndbw` +
   `Wit.NdbFast.nodedb_lookup_callee_ndbW` (`279` ticks).
Total: `1 + 19 + 1 + 279 = 300` ticks!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.Tight2.WsGetCodeFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Band3.WsShortFastG

variable {σ : Type}

def bWsGetCodeFast : Nat := 1 + Copy.Tiny.tinyCopy 32 + (1 + Wit.NdbFast.bNdbLookupFast + 0)

theorem ws_get_code_cost_G :
    Inv.CalleeCostP σ guestCtx (nm "ws_get_code") WsGPre bWsGetCodeFast := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hMemeq : CSumm σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "memeq")
      ⟨[.any, .any, .any], [], [], false⟩ [] := ctab% Frames.tab26_guestR
  have hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR) := by decide
  intro vs body callee rs hl
  rw [hF.hX] at hl
  obtain ⟨rfl, -, A, rfl, hA, hla⟩ := lookupCode_one MemSafe.Sc.code_ws hl
  obtain ⟨K, rfl⟩ := val_of_shapeEq_one hA
  intro s0 hs0 ⟨hloc, Γ, p, hG, hp⟩ hg0
  have lK : s0.locals.lookup (nm "code_hash") = some (.val (.word K)) := by rw [hloc]; exact hla
  have hBody : Inv.CostP σ guestCtx
      (fun u => G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ u ∧
                u.locals.lookup (nm "code_hash") = some (.val (.word K)))
      MemSafe.Sc.wsBody bWsGetCodeFast := by
    unfold MemSafe.Sc.wsBody bWsGetCodeFast
    refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_
      (summ_funSpec hMemeq) ?_
    · intro u _ _ avs havs _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv havs
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨_, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [ev_cw] at h3; cases h3
      exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
    · intro u hu ⟨hGu, lKu⟩ avs havs cal v st hR hst hsh
      have hlen : avs.length = 3 := by rw [Rec.evs_len2 havs]; rfl
      have hGe : G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u cal) :=
        G_congr hH rfl rfl rfl rfl hGu
      obtain ⟨p0, hp0, -⟩ := id hGu
      obtain ⟨Γ1, p1, p2, core, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p0, hp0, MemSafe.WaveHelpers.argsOK_any (by simp) (by rw [hlen]; rfl)⟩ (fun c hc => absurd hc (by simp))
      have hG1 : G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ1
          (setVarHOLFinite (nm "eq") v { st with locals := u.locals }) :=
        G_congr (s := st) hH rfl rfl rfl rfl core.2.2.2.2.2.1
      have lK1 : (setVarHOLFinite (nm "eq") v { st with locals := u.locals }).locals.lookup
          (nm "code_hash") = some (.val (.word K)) := by
        rw [lk_set_ne _ _ (by decide)]; exact lKu
      refine Inv.CostP.pre (P := fun t => G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ1 t ∧
          t.locals.lookup (nm "code_hash") = some (.val (.word K))) ?_
        (fun t _ ht => by subst ht; exact ⟨hG1, lK1⟩)
      have hIte : Inv.CostP σ guestCtx
          (fun t => G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ1 t ∧
                    t.locals.lookup (nm "code_hash") = some (.val (.word K)))
          (.ite (.cmp .notEqual (lv (nm "eq")) (cw 0)) (.return (.rstruct [cw 0, cw 0])) .skip) 0 :=
        (Inv.costP_ite (Ba := 0) (Bb := 0)
          (Inv.costP_of_cost (cost_return _))
          (Inv.costP_of_cost cost_skip)).mono (by omega)
      have hIteH : Hoare σ guestCtx
          (fun t => G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ1 t ∧
                    t.locals.lookup (nm "code_hash") = some (.val (.word K)))
          (.ite (.cmp .notEqual (lv (nm "eq")) (cw 0)) (.return (.rstruct [cw 0, cw 0])) .skip)
          (fun r t => r = none →
            G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ1 t ∧
            t.locals.lookup (nm "code_hash") = some (.val (.word K))) :=
        hoare_ite
          (hoare_return (fun _ _ _ _ _ h => by cases h))
          (hoare_skip (fun _ _ h _ => h.1))
      refine (Inv.costP_seq (Bb := 1 + Wit.NdbFast.bNdbLookupFast) hIte hIteH ?_).mono (by omega)
      have hnl_any : Inv.CalleeCostP σ guestCtx (nm "nodedb_lookup")
          (fun vs s => ∃ db key : BitVec 64, vs = [.val (.word db), .val (.word key)] ∧
            ∃ H : Nat, H ≤ heapEnd ∧ Spec.Mpt.Leaves.NdbW db H s.memory)
          Wit.NdbFast.bNdbLookupFast := by
        intro vs2 body2 callee2 rs2 hl2 s2 hs2 ⟨hloc2, db, key, hvs2, H, hHle, hN⟩ hg2
        exact Wit.NdbFast.nodedb_lookup_callee_ndbW hHle vs2 body2 callee2 rs2 hl2 s2 hs2
          ⟨hloc2, db, key, hvs2, hN⟩ hg2
      refine (Band.costP_decCall hnl_any ?_ (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ =>
        Inv.costP_of_cost (cost_seq (cost_ite (cost_raise _ _) cost_skip) (cost_return _)))).mono (by omega)
      intro s2 hs2 ⟨hG2, lK2⟩ vs2 hvs2 cal2
      obtain ⟨u1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨u2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨w, hw, hnn, rfl⟩ := MemSafe.Dn.ws_load hs2 (k := 16) (by decide) h1
      obtain ⟨p3, hp3, hord3, hN⟩ := MemSafe.Sc.ws_codedb_ndbw hGT hG2 hw hnn
      rw [ev_lv, lK2] at h2; cases h2
      exact ⟨rd s2.memory (w + BitVec.ofNat 64 16), K, rfl, p3.hp, hord3.2.1, hN⟩
  exact hBody s0 hs0 ⟨hG, lK⟩ hg0

#eval ("bWsGetCodeFast", bWsGetCodeFast)
end InitECandidate.Solver.Tight2.WsGetCodeFast

#print axioms InitECandidate.Solver.Tight2.WsGetCodeFast.ws_get_code_cost_G
