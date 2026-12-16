import InitECandidate.Solver.Bnm.TxPutFast
import InitECandidate.Solver.Bnm.RlpTiny
import InitECandidate.Solver.MemSafe.Rec.PayAu
import InitECandidate.Solver.Spec.Inv.HtabSet

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.TxLenFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Rec

variable {σ : Type}

/-! Short byte copies in the access-list record writer. -/

theorem c14s : Cost σ guestCtx otS14 (1 + RlpTiny.rebSplitPrice 32) := by
  unfold otS14 otS15
  exact Cost.mono (cost_seq (RlpTiny.call_reb_split (by decide) _ (by intro _ _ h; cases h))
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by decide)

theorem alc13s : Cost σ guestCtx otS13 (W32 * ((1 + RlpTiny.rebSplitPrice 32) + 1)) :=
  cost_while_hit_div (base := nm "keys") (i := nm "j") (k := 32) (by decide) (by decide)
    c14s inner_hits (by decide_cbv) (by decide_cbv)

theorem leaf6s : Cost σ guestCtx (fstS otS6) (1 + RlpTiny.rebSplitPrice 20) := by
  unfold fstS otS6
  exact RlpTiny.call_reb_split (by decide) _ (by intro _ _ h; cases h)

abbrev outerPriceSplit : Nat :=
  1 + 67 + (22 + (0 + ((1 + RlpTiny.rebSplitPrice 20) + (0 +
    (22 + (0 + (W32 * ((1 + RlpTiny.rebSplitPrice 32) + 1) + 0)))))))

theorem outer_costSplit : Cost σ guestCtx TxAl.outerBody outerPriceSplit := by
  rw [otS0_eq]
  have c12 : Cost σ guestCtx otS12 _ := cost_seq alc13s (cost_assign _ _ _)
  have c9 : Cost σ guestCtx otS9 _ := cost_seq (cost_assign _ _ _) (cost_dec (cost_dec c12))
  have c8 := seqP (σ := σ) (p := otS8) rfl leaf8w c9
  have c7 : Cost σ guestCtx otS7 _ := cost_seq (cost_assign _ _ _) c8
  have c6 := seqP (σ := σ) (p := otS6) rfl leaf6s c7
  have c5 : Cost σ guestCtx otS5 _ := cost_seq (cost_assign _ _ _) c6
  have c4 := seqP (σ := σ) (p := otS4) rfl leaf4w c5
  have c3 : Cost σ guestCtx otS3 _ := cost_decCall lhlw c4
  exact cost_dec (cost_dec (cost_dec c3))

/-! Access-list payload length: two 67-tick header calls per stride-24 record. -/

abbrev alpBodyFast : Nat := 1 + 67 + (1 + 67 + 0)

theorem alp_loop_cost : Cost σ guestCtx alpLoop alpBodyFast := by
  unfold alpLoop alpBodyFast
  exact cost_dec (cost_decCall lhlw (cost_dec (cost_decCall lhlw
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))

private theorem load_hit_addr {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64}
    {w : BitVec 64} {v : ValueHOL 64}
    (ha : ev s a = some (.val (.word w))) (h : ev s (.load .one a) = some v) : s.memaddrs w := by
  simp only [ev, evalHOLExact] at h ha
  split at h
  · split at h
    · rename_i w' hw'
      rw [ha] at hw'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
      subst hw'
      rw [memLoadHOLExact] at h
      split at h
      · rename_i hd
        simpa using hd
      · simp at h
    · simp at h
  · simp at h

theorem alp_hits {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx) (hc : Completes t alpLoop) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "recs") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧ t.memaddrs (R + I * 24 + 16) := by
  unfold alpLoop at hc
  obtain ⟨v1, hv1, -⟩ := TxAl.dec_completes hc
  obtain ⟨x, y, hx, hy, -⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hv1
  obtain ⟨w, hw, -, hv⟩ := Spec.Mpt.Leaves.ev_load1_inv' hy
  obtain ⟨R, Y, Z, hR, hY, hZ, hwEq⟩ := InitECandidate.Solver.Spec.Inv.ev_add3_inv hw
  rw [ev_cw] at hZ
  cases hZ
  obtain ⟨I, K, hI, hK, hYeq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hY
  rw [ev_cw] at hK
  cases hK
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hYeq hwEq
  subst Y
  cases hwEq
  have hidx : R + (I * 24#64 + 16#64) = R + I * 24 + 16 := by bv_omega
  exact ⟨R, I, hR, hI, by rw [← hidx]; exact load_hit_addr hw hy⟩

abbrev alpPriceFast : Nat := W24 * (alpBodyFast + 1)

theorem alp_while_cost :
    Cost σ guestCtx (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) alpLoop) alpPriceFast := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (AddrDec.cost_while_addrM TxAl.recAddr lo (L + alignSlack 64) 24 24 (by decide)
    (by unfold addrStepMax at hL; omega) alp_loop_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := alp_hits ht hc
    have hw : TxAl.recAddr t = some (R + I * 24 + 16) := by
      unfold TxAl.recAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * 24 + 16, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)), 24, by decide, by decide, ?_⟩
    have hI' := stepsB_sound (σ := σ) (nm "i") true alpLoop (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "recs") alpLoop (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold TxAl.recAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul]
    bv_omega
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.add_le_add_right (Nat.div_le_div_right (by omega)) 1)

theorem access_list_payload_len_fast_cost :
    CalleeCost σ guestCtx (nm "access_list_payload_len") alpPriceFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_access_list_payload_len] at hc
  have hact : actual = alpBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold alpBody
  exact cost_dec (cost_dec (cost_seq (Bp := alpPriceFast) (Bq := 0) alp_while_cost (cost_return _)))

abbrev apPriceFast : Nat :=
  1 + alpPriceFast + (1 + 21 + (W24 * (outerPriceSplit + 1) + 0))

theorem ap_costFast : CalleeCost σ guestCtx (nm "tx_put_access_list") apPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := lookupCode_some lookup
  rw [guestCtx_code, TxAl.code_ap] at hc
  have body : actual = TxAl.apBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold TxAl.apBody
  exact cost_decCall access_list_payload_len_fast_cost
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq (outerLoop_costB_div outer_costSplit) (cost_return _)))))

/-! Small callees used by authorization payload lengths. -/

theorem tx_u256_encoded_len_fast_cost :
    CalleeCost σ guestCtx (nm "tx_u256_encoded_len") 6 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_tx_u256_encoded_len] at hc
  have hact : actual = tuelBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold tuelBody
  exact cost_decCall (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_byte_length") (B := 5) (by decide_cbv))
    (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_seq (cost_ite (cost_ite (cost_return _) cost_skip) cost_skip) (cost_return _)))

theorem rlp_word_encoded_len_fast_cost :
    CalleeCost σ guestCtx (nm "rlp_word_encoded_len") 10 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_rlp_word_encoded_len] at hc
  have hact : actual = rwelBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold rwelBody
  exact cost_seq (cost_ite (cost_return _) cost_skip)
    (cost_decCall RlpSmall.rlp_be_len_cost (cost_return _))

theorem auth_payload_len_fast_cost :
    CalleeCost σ guestCtx (nm "auth_payload_len") 43 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_auth_payload_len] at hc
  have hact : actual = aplBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold aplBody
  exact cost_decCall tx_u256_encoded_len_fast_cost
    (cost_decCall rlp_word_encoded_len_fast_cost
      (cost_decCall rlp_word_encoded_len_fast_cost
        (cost_decCall tx_u256_encoded_len_fast_cost
          (cost_decCall tx_u256_encoded_len_fast_cost (cost_return _)))))

abbrev aulBodyFast : Nat := 1 + 43 + (1 + 67 + 0)

theorem aul_loop_cost : Cost σ guestCtx aulLoop aulBodyFast := by
  unfold aulLoop aulBodyFast
  exact cost_decCall auth_payload_len_fast_cost (cost_decCall lhlw
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))

theorem aul_hits : HitsAt (σ := σ) (nm "recs") (nm "i") 120 aulLoop := by
  intro t ht hc
  unfold aulLoop at hc
  unfold Completes at hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc
  dsimp only at hc
  cases hvs : evs t [.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]]] with
  | none =>
    rw [show evalListHOLFinite t (h := fun a => Classical.propDecidable (t.memaddrs a))
      [.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]]] = none from hvs] at hc
    simp at hc
  | some vs =>
    rw [show evalListHOLFinite t (h := fun a => Classical.propDecidable (t.memaddrs a))
      [.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]]] = some vs from hvs] at hc
    obtain ⟨v, vs', rfl, hva, hvs'⟩ := evs_cons_inv hvs
    rw [evs_nil] at hvs'
    cases hvs'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hva
    obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hva
    refine ⟨R, I, hR, hI, ?_⟩
    rw [← hW]
    dsimp only at hc
    rw [ht.1] at hc
    split at hc
    · rcases hc with h | h <;> simp at h
    · rename_i bd callee rs hl
      split at hc
      · rcases hc with h | h <;> simp at h
      · cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite t callee) bd with
        | mk r st =>
          rw [ho] at hc
          dsimp only at hc
          cases r with
          | none => rcases hc with h | h <;> simp at h
          | some rv =>
            cases rv with
            | returned v =>
              exact TxPutFast.auth_payload_len_spec (σ := σ) [.val (.word (x + y))] bd callee rs hl
                (callEntryStateHOLFinite t callee) ht rfl (.returned v) (by rw [ho]) v rfl (x + y) rfl
            | _ => rcases hc with h | h <;> simp at h

abbrev aulPriceFast : Nat := TxPutFast.W120 * (aulBodyFast + 1)

theorem aul_while_cost :
    Cost σ guestCtx (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) aulLoop) aulPriceFast := by
  exact cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
    aul_loop_cost aul_hits (by decide_cbv) (by decide_cbv)

theorem auth_list_payload_len_fast_cost :
    CalleeCost σ guestCtx (nm "auth_list_payload_len") aulPriceFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_auth_list_payload_len] at hc
  have hact : actual = aulBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold aulBody
  exact cost_dec (cost_dec (cost_seq (Bp := aulPriceFast) (Bq := 0) aul_while_cost (cost_return _)))

abbrev authPriceFast : Nat :=
  1 + aulPriceFast + (1 + 21 + (TxPutFast.W120 * (485331305304 + 1) + 0))

theorem tx_put_authorizations_fast_cost :
    CalleeCost σ guestCtx (nm "tx_put_authorizations") authPriceFast := by
  intro vs actual callee rs hl
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_tx_put_authorizations)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 326) (by decide)) ⟨_, rfl⟩
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hnm : (declPair Guest.Software.guestFn_tx_put_authorizations).1 = nm "tx_put_authorizations" := by decide_cbv
  rw [hnm] at hcode
  rw [hcode] at hc
  have hact : actual = (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbd : (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 =
      .decCall (nm "total") .one (nm "auth_list_payload_len") [lv (nm "recs"), lv (nm "n")]
        (.decCall (nm "w") .one (nm "rlp_encode_list_header") [lv (nm "dst"), lv (nm "total")]
          (.dec (nm "p") .one (.op .add [lv (nm "dst"), lv (nm "w")])
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) TxPutFast.authLoopBody)
                    (.return (.op .sub [lv (nm "p"), lv (nm "dst")])))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  exact cost_decCall auth_list_payload_len_fast_cost
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq
        (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
          TxPutFast.auth_body_cost TxPutFast.auth_hits (by decide_cbv) (by decide_cbv))
        (cost_return _)))))

end InitECandidate.Solver.Bnm.TxLenFast
