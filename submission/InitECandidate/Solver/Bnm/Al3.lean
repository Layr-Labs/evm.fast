import InitECandidate.Solver.Bnm.Al
import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Walk.HFind

/-!
# `tx_put_access_list` over `RlpSmall` + stride-divided loops

* Inner key loop (`otS13`): `otS14` calls `rlp_encode_bytes(_, _, 32)` (`16410` via `RlpSmall.rlp_encode_bytes_small_cost`),
  bounded by `cost_while_hit_div` with stride `32` (`~1.76 × 10^13`, was `5.90 × 10^21`).
* Record leaves (`otS4`, `otS6`, `otS8`): `rlp_encode_list_header` (`21`) and `rlp_encode_bytes(_, _, 20)` (`16410`).
* Outer record loop (`TxAl.outerBody`): `AddrDec.cost_while_addrM` with stride `24` (`~2.52 × 10^22`, was `2.24 × 10^32`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem call_reb_small {dst src : ExpHOL 64} {n : Nat} (hn : n ≤ 4096)
    (info : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64)))
    (hinfo : ∀ r h, info ≠ some (r, some h)) :
    Cost σ guestCtx (.call info (nm "rlp_encode_bytes") [dst, src, cw n]) (1 + RlpSmall.rebSmallPrice) := by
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
        have hpre : Copy.CopyPre vs (callEntryStateHOLFinite s callee) := by
          obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
          obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
          obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
          rw [evs_nil] at h3; cases h3
          rw [ev_cw] at hc; cases hc
          exact ⟨BitVec.ofNat 64 n, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hn⟩
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + RlpSmall.rebSmallPrice := by
          intro r st heq hr
          have h1 := RlpSmall.rlp_encode_bytes_small_cost (σ := σ) vs body callee rs hl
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

theorem c14w : Cost σ guestCtx otS14 16411 := by
  unfold otS14 otS15
  exact Cost.mono (cost_seq (call_reb_small (by decide) _ (by intro _ _ h; cases h))
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by decide)

abbrev W32 : Nat := (2 ^ 35 + 8) / 32 + 2

theorem alc13w : Cost σ guestCtx otS13 (W32 * (16411 + 1)) :=
  cost_while_hit_div (base := nm "keys") (i := nm "j") (k := 32) (by decide) (by decide) c14w inner_hits
    (by decide_cbv) (by decide_cbv)

theorem leaf8w : Cost σ guestCtx (fstS otS8) 22 := by
  unfold fstS otS8
  exact Cost.mono (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h)) (by decide)

theorem leaf6w : Cost σ guestCtx (fstS otS6) 16411 := by
  unfold fstS otS6
  exact call_reb_small (by decide) _ (by intro _ _ h; cases h)

theorem leaf4w : Cost σ guestCtx (fstS otS4) 22 := by
  unfold fstS otS4
  exact Cost.mono (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h)) (by decide)

theorem lhlw : CalleeCost σ guestCtx (nm "rlp_list_header_len") 67 :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)

abbrev outerPrice3 : Nat :=
  1 + 67 + (22 + (0 + (16411 + (0 +
    (22 + (0 + (W32 * (16411 + 1) + 0)))))))

theorem outer_cost3 : Cost σ guestCtx TxAl.outerBody outerPrice3 := by
  rw [otS0_eq]
  have c12 : Cost σ guestCtx otS12 _ := cost_seq alc13w (cost_assign _ _ _)
  have c9 : Cost σ guestCtx otS9 _ := cost_seq (cost_assign _ _ _) (cost_dec (cost_dec c12))
  have c8 := seqP (σ := σ) (p := otS8) rfl leaf8w c9
  have c7 : Cost σ guestCtx otS7 _ := cost_seq (cost_assign _ _ _) c8
  have c6 := seqP (σ := σ) (p := otS6) rfl leaf6w c7
  have c5 : Cost σ guestCtx otS5 _ := cost_seq (cost_assign _ _ _) c6
  have c4 := seqP (σ := σ) (p := otS4) rfl leaf4w c5
  have c3 : Cost σ guestCtx otS3 _ := cost_decCall lhlw c4
  exact cost_dec (cost_dec (cost_dec c3))

abbrev W24 : Nat := (2 ^ 35 + 8 + 23) / 24 + 1

theorem outerLoop_costB_div {B : Nat} (hb : Cost σ guestCtx TxAl.outerBody B) :
    Cost σ guestCtx (.while (.cmp .lower (.var .local (nm "i")) (.var .local (nm "n"))) TxAl.outerBody)
      (W24 * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (AddrDec.cost_while_addrM TxAl.recAddr lo (L + alignSlack 64) 24 24 (by decide)
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := TxAl.outer_hit hc
    have hw : TxAl.recAddr t = some (R + I * 24 + 16) := by
      unfold TxAl.recAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * 24 + 16, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)), 24, by decide, by decide, ?_⟩
    have hI' := stepsB_sound (σ := σ) (nm "i") true TxAl.outerBody TxAl.steps_i t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "recs") TxAl.outerBody TxAl.keeps_recs t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold TxAl.recAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul]
    bv_omega
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.add_le_add_right (Nat.div_le_div_right (by omega)) 1)

abbrev apPriceW (B : Nat) : Nat :=
  1 + 2527203938098208571529 + (1 + 21 + (W24 * (B + 1) + 0))

theorem ap_cost3 : CalleeCost σ guestCtx (nm "tx_put_access_list") (apPriceW outerPrice3) := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, TxAl.code_ap] at hc
  have body : actual = TxAl.apBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold TxAl.apBody
  exact cost_decCall (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv))
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq (outerLoop_costB_div outer_cost3) (cost_return _)))))

#print axioms ap_cost3

end InitECandidate.Solver.Bnm
