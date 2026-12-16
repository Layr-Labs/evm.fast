import InitECandidate.Solver.Band3.GetStorage
import InitECandidate.Solver.Band3.GetStorageOriginalG
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Walk.HFind23

/-!
# Fast `get_storage` (`gsBFast`)

Uses the proven fast `sk_make` (`36`), `htab_set` (`Htab.bSetFast = 31,459,014`),
`stor_lookup` (`88,046,829,666`), `record_pre_state_read` (`180,388,626,655`)
and nested `wgsBFast` bounds, deriving the `htab_set` `NewLeafPre` from `G`
via `Htab.newLeafPre_of_G`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Spec.Mpt.Leaves (ev_load1_inv' ev_add2_inv')

variable {σ : Type}

def gsBFast : Nat :=
  1 + Htab.bSkMakeFast + (1 + Htab.bSetFast + 0 + (1 + bStorFast + (max 0 0 +
    (1 + bStorFast + 0 + (max 0 0 + (1 + bRpsrFast + 0 + (1 + wgsBFast + 0)))))))

set_option linter.unusedVariables false in
/-- **Band item #16**: `get_storage`'s conditional cost with fast prices. -/
theorem gs_condCost_fast
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    CondCost σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage") gsSig
      (fun _ s _ => Frames.JrNZ s) gsBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_gs (by decide) hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, hJ⟩ hg
  obtain ⟨w, hw, hbw⟩ := auxA_init2 (sg := gsSig) rfl hargs (callee := callee) hA
  have main : Inv.CostP σ guestCtx (PGt Types.guestC (Hooks.guestHooksR (σ := σ)) AuxJ)
      gsBody gsBFast := by
    unfold gsBody gsBFast
    -- `k = sk_make(addr, key)`
    refine costP_decCall_S hH (Aux' := AuxK) (PreC := fun _ _ => True) cs_sk
      (Inv.calleeCostP_of_calleeCost
        (Htab.sk_make_cost_fast (σ := σ)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee => ⟨hargs_any (by simp) rfl hvs, ?_⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs _ hcore hq => ?_) ?_
    · intro c hc hne
      simp only [List.mem_singleton] at hc
      subst hc
      obtain ⟨e, he, het, hgw⟩ := Frames.sk_obj hG hA.2
      exact ⟨e, he, het, hgw⟩
    · obtain ⟨K, rfl⟩ := val_of_shapeEq_one' hsh
      have hstp := stp_of_core_s hH hG hcore
      refine ⟨⟨auxA_step hA.1 hstp (lk_sv (by decide) _ st s.locals),
        jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩, K, lk_set_self _ _ _, ?_⟩
      have hfit : Fits Γ' (.ptr tB64) K := by
        have := hcore.2.2.2.2.2.2.2.2.2 (.val (.word K)) rfl 0 (.fits (.ptr 24)) K rfl
          (by simp [flattenHOL])
        exact this
      exact b64_buf52 (s := setVarHOLFinite (nm "k") (.val (.word K)) { st with locals := s.locals })
        ((Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1)
        ((Frames.ptrsOf_congr rfl).trans hcore.2.1) hfit
    -- `htab_set(lds (ts + 24), k, 1)`
    refine costP_seq_callD_S hH (Aux' := AuxJ) (PreC := Htab.NewLeafPre) cs_set52
      (Htab.htab_set_cost_fast (σ := σ))
      (fun s hs0 hP vs hvs callee => by
        obtain ⟨Γ, p, hG, hp, hA⟩ := hP
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        rw [ev_cw] at h3; cases h3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "ts") (t := tTS) (by decide) (k := 3)
          (th := tHTh52) (off := 24) rfl (by omega) (by decide) rfl h1
        obtain ⟨K, hKl, hKb⟩ := hA.2
        rw [ev_lv, hKl] at h2; cases h2
        obtain ⟨o, ho, hob, hoty⟩ := hT
        have hGce : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
          (Frames.G_locFree hH s _ _).mpr hG
        have hnl : Htab.NewLeafPre [.val (.word T), .val (.word K), .val (.word (BitVec.ofNat 64 1))]
            (callEntryStateHOLFinite s callee) :=
          Htab.newLeafPre_of_G (Hooks.htabHooks_guestR (σ := σ)) hGce ho hob (by rw [hoty]; decide)
        exact hnl)
      (fun s hs0 Γ p hG _ hA vs hvs callee => ?_)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1.1 (stp_of_core_s hH hG hcore) rfl,
          jrNZ_core (sg := HtabEntries.setSig tHTh52) jrPG_guest (by simp [HtabEntries.setSig, Frames.jrOut_iff]) hA.1.2 hcore rfl⟩) ?_
    · obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3
      cases hr3
      obtain ⟨K, hKl, hKb⟩ := hA.2
      rw [ev_lv, hKl] at h2
      cases h2
      rw [ev_cw] at h3
      cases h3
      obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "ts") (t := tTS) (by decide) (k := 3)
        (th := tHTh52) (off := 24) rfl (by omega) (by decide) rfl h1
      exact ⟨argsOK_set52 hT hKb, reqOK_anyG capsHT_any⟩
    -- `var v = stor_lookup(lds (ts + 32), addr, key)`
    refine costP_decCall_S hH (Aux' := AuxJ) (PreC := fun _ _ => True) cs_stor
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "stor_lookup") (B := bStorFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) (lk_sv (by decide) v st s.locals),
          jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩) ?_
    unfold gsGuardV
    refine costP_guard ?_
    -- `v = stor_lookup(lds (bs + 32), addr, key)`
    refine costP_seq_callA_S hH (Aux' := AuxJ) (PreC := fun _ _ => True) cs_stor
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "stor_lookup") (B := bStorFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) (lk_set_ne _ _ (by decide)),
          jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩) ?_
    refine costP_guard ?_
    -- `record_pre_state_read(addr)`
    refine costP_seq_callD_S hH (Aux' := AuxJ) (PreC := fun _ _ => True) cs_rpsr
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "record_pre_state_read") (B := bRpsrFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ hA vs hvs callee => by
        obtain ⟨A, hAl, hb⟩ := hA.1
        exact ⟨argsOK_addr20 rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) rfl,
          jrNZ_core (sg := ⟨[.buf 20], [], [], true⟩) jrPG_guest (by simp [Frames.jrOut_iff]) hA.2 hcore rfl⟩) ?_
    -- `var r = ws_get_storage(addr, key); return r`
    refine Band.costP_decCall (wgs_condCost_fast (σ := σ) hGT) ?_ (funSpec_true _) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, -⟩ := hP
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        hargs_any (by simp [wgsSig]) rfl hvs, trivial⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_return _)
  exact main s hs ⟨Γ, p, hG, hp, ⟨w, by rw [hloc]; exact hw, hbw⟩, hJ⟩ hg

#eval ("gsBFast", gsBFast)

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.gs_condCost_fast
