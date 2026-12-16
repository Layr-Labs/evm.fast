import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.Copy.Tiny

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.RlpTiny
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Bnm.RlpSmall

variable {σ : Type}

abbrev rebSplitPrice (M : Nat) : Nat := 22 + Copy.Tiny.splitCopy M

theorem rlp_encode_bytes_split_cost {M : Nat} (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (Copy.Tiny.CopyPreM M) (rebSplitPrice M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
      rebBody (rebSplitPrice M) := by
    unfold rebBody
    have hcp : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "src"))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.var .local (nm "b"))) (ProgHOL.return ((cw 1)))) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.decCall (nm "h") .one (nm "rlp_write_header") [ExpHOL.var .local (nm "dst"), (cw 128), ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), ExpHOL.var .local (nm "h")], ExpHOL.var .local (nm "src"), ExpHOL.var .local (nm "n")]) (ProgHOL.return (ExpHOL.op .add [ExpHOL.var .local (nm "h"), ExpHOL.var .local (nm "n")])))))
        (max (max (0 + 0) 0) 0 + (1 + 20 + (1 + Copy.Tiny.splitCopy M + 0))) := by
      refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
        ?_ ?_
      · intro t _ htn _ hr
        have hk := keepsB_sound (σ := σ) (nm "n")
          (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
            (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
              (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
                (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
                .skip))
            .skip) (by decide) t (Or.inl hr)
        exact hk.trans htn
      · refine Spec.Mpt.costP_decCall rlp_write_header_cost (funSpec_true _) ?_
        intro t _ htn _ _ _ v1 st1 _ _
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (Copy.Tiny.memcpy_split hM guestCtx_code) ?_
        intro u _ hu vs2 hvs2 _
        subst hu
        obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
        obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
        obtain ⟨c, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
        rw [evs_nil] at h4; cases h4
        have hun : (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }).locals.lookup (nm "n") =
            some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide)]; exact htn
        rw [show ev (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }) (.var .local (nm "n")) =
            some (.val (.word N)) from hun] at hc3
        cases hc3
        exact ⟨N, rfl, hle⟩
    exact hcp.mono (by unfold rebSplitPrice; omega)
  exact hbody s hs hn hg

theorem call_reb_split {dst src : ExpHOL 64} {n : Nat} (hn : n ≤ 4096)
    (info : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64)))
    (hinfo : ∀ r h, info ≠ some (r, some h)) :
    Cost σ guestCtx (.call info (nm "rlp_encode_bytes") [dst, src, cw n]) (1 + rebSplitPrice n) := by
  apply Inv.cost_of_costP_true
  intro s hs _ hto
  revert hto
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro _; dsimp only; omega
    · rename_i body callee rs hl
      split
      · intro hto; exact absurd rfl hto.1
      · rename_i hclk
        have hpre : Copy.Tiny.CopyPreM n vs (callEntryStateHOLFinite s callee) := by
          obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
          obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
          obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
          rw [evs_nil] at h3; cases h3
          rw [ev_cw] at hc; cases hc
          exact ⟨BitVec.ofNat 64 n, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + rebSplitPrice n := by
          intro r st heq hr
          have h1 := rlp_encode_bytes_split_cost (σ := σ) hn vs body callee rs hl
            (callEntryStateHOLFinite s callee) hs ⟨rfl, hpre⟩ (by rw [heq]; exact hr)
          rw [heq] at h1
          simp only [callEntryStateHOLFinite] at h1
          omega
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none =>
            intro _
            have h1 := hb _ _ ho (by simp [Good])
            dsimp only; omega
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · cases info with
                | none =>
                  intro _
                  have h1 := hb _ _ ho (by simp [Good])
                  simp only [emptyLocalsHOLFinite]; omega
                | some ri =>
                  cases ri with
                  | mk ret hdl =>
                    cases ret with
                    | none =>
                      intro _
                      have h1 := hb _ _ ho (by simp [Good])
                      dsimp only; omega
                    | some kv =>
                      dsimp only
                      split
                      · intro _
                        have h1 := hb _ _ ho (by simp [Good])
                        cases kv.1 <;> simp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite] <;> omega
                      · intro _
                        have h1 := hb _ _ ho (by simp [Good])
                        dsimp only; omega
              · intro _
                have h1 := hb _ _ ho (by simp [Good])
                dsimp only; omega
            | exception eid ev =>
              dsimp only
              cases info with
              | none =>
                intro _
                have h1 := hb _ _ ho (by simp [Good])
                simp only [emptyLocalsHOLFinite]; omega
              | some ri =>
                cases ri with
                | mk ret hdl =>
                  cases hdl with
                  | none =>
                    intro _
                    have h1 := hb _ _ ho (by simp [Good])
                    simp only [emptyLocalsHOLFinite]; omega
                  | some h => exact absurd rfl (hinfo ret h)
            | _ =>
              intro hto
              have h1 := hb _ _ ho (by simp_all [Good])
              simp only [emptyLocalsHOLFinite]; omega

end InitECandidate.Solver.Bnm.RlpTiny
