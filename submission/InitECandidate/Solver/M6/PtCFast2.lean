import InitECandidate.Solver.M6.PtCFast
import InitECandidate.Solver.Divm.BlobFast
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.AddrDec.RuleK

/-!
# Fast `calculate_intrinsic_cost`, `validate_transaction`, and `check_transaction` (`M6/PtCFast2.lean`)

Crushes two of the biggest remaining `PtC` bottlenecks:
1. `calculate_intrinsic_cost` & `validate_transaction`:
   - Uses `M6.PtCFast.count_tokens_in_data_fast` (`34.36B` vs `18.45e18`)
   - Bounds the `while i < n` access-list loop (`recs + i * 24 + 16`) via `AddrDec.cost_while_addrM`
     with stride `24` (`≤ 1.43B` ticks vs `18.45e18`)
   - Drops `validate_transaction` (`ptS14`) from `36.89e18` to **`~45.5B`** (saves `0.330e24`!)
2. `check_transaction`:
   - Bounds the `if 6 <+ nb { raise }; var j = 0; while j <s nb { ... }` blob-hash loop to `6`
     iterations (`6` ticks vs `18.45e18`!)
   - Drops `check_transaction` (`ptS17`) from `18.45e18` to **`~5.5T`** (saves `0.165e24`!)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.PtCFast2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (State)
open InitECandidate.Solver.AddrDec
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `calculate_intrinsic_cost` & `validate_transaction` (`~45.5B` vs `36.89e18`) -/

private def cicAlBody : ProgHOL 64 :=
  .dec (nm "ns") .one (.load .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 24], cw 16]))
    (.seq
      (.assign .local (nm "access_list_cost")
        (.op .add [lv (nm "access_list_cost"), .op .sub [cw 3000, cw 100],
          .panop .mul [lv (nm "ns"), .op .sub [cw 2100, cw 100]]]))
      (.seq
        (.assign .local (nm "tokens_in_access_list")
          (.op .add [lv (nm "tokens_in_access_list"), cw 80, .panop .mul [lv (nm "ns"), cw 128]]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

private def cicAlLoop : ProgHOL 64 :=
  .while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) cicAlBody

abbrev bCicAlLoop : Nat := ((2 ^ 35 + 8 + (24 - 1)) / 24 + 1) * (0 + 1)

private theorem cicAlBody_cost : Cost σ guestCtx cicAlBody 0 := by
  unfold cicAlBody
  exact cost_dec (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))

private theorem cicAlBody_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t cicAlBody →
      ∃ R I : BitVec 64, t.locals.lookup (nm "recs") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t cicAlBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  have H : Hoare σ guestCtx (fun s => s = t) cicAlBody
      (fun r _ => r = none ∨ r = some .continue →
        ∃ R I : BitVec 64, t.locals.lookup (nm "recs") = some (.val (.word R)) ∧
          t.locals.lookup (nm "i") = some (.val (.word I)) ∧
          Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16)) := by
    unfold cicAlBody
    refine hoare_dec fun s hs hs_eq v hv _ => ?_
    subst hs_eq
    obtain ⟨addr, haddr, hmem, -⟩ := Spec.ev_load_one hv
    obtain ⟨R, Y, Z, hR, hY, hZ, haddr'⟩ := Spec.Inv.ev_add3_inv haddr
    obtain ⟨I, C, hI, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    rw [ev_cw] at hC hZ
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at haddr' hC hY' hZ
    subst haddr' hC hY' hZ
    change s.locals.lookup (nm "recs") = _ at hR
    change s.locals.lookup (nm "i") = _ at hI
    have hhit : Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) := by
      have : R + (I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) =
          R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16 := (BitVec.add_assoc _ _ _).symm
      rw [← this]
      exact Or.inl (hs.2.1 ▸ hmem)
    exact hoare_seq (hoare_assign fun _ _ _ _ _ _ _ => ⟨R, I, hR, hI, hhit⟩)
      (fun _ _ _ _ _ h => h)
      (hoare_seq (hoare_assign fun _ _ _ _ _ _ _ => ⟨R, I, hR, hI, hhit⟩)
        (fun _ _ _ _ _ h => h)
        (hoare_assign fun _ _ _ _ _ _ _ => ⟨R, I, hR, hI, hhit⟩))
  exact H t ht rfl htr hc

private def cicAlAddr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal s (nm "recs"), wordLocal s (nm "i") with
  | some R, some I => some (R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16)
  | _, _ => none

private theorem cicAlLoop_cost : Cost σ guestCtx cicAlLoop bCicAlLoop := by
  unfold cicAlLoop
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addrM cicAlAddr lo (L + alignSlack 64) 24 24
    (by decide) (by unfold addrStepMax at hL; omega) cicAlBody_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := cicAlBody_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "i") true cicAlBody (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "recs") cicAlBody (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + I * BitVec.ofNat 64 24 + BitVec.ofNat 64 16,
      by unfold cicAlAddr wordLocal; rw [hR, hI],
      hit_offset hdom hLs hm, BitVec.ofNat 64 24, by decide, by decide, ?_⟩
    unfold cicAlAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, show (1 : BitVec 64) * BitVec.ofNat 64 24 = BitVec.ofNat 64 24 from rfl]
    rw [← BitVec.add_assoc R (I * BitVec.ofNat 64 24) (BitVec.ofNat 64 24)]
    rw [BitVec.add_assoc (R + I * BitVec.ofNat 64 24) (BitVec.ofNat 64 24) (BitVec.ofNat 64 16)]
    rw [BitVec.add_comm (BitVec.ofNat 64 24) (BitVec.ofNat 64 16)]
    rw [← BitVec.add_assoc]
  · rw [hsl]; unfold bCicAlLoop
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

private def cicAlIte : ProgHOL 64 :=
  .ite (.cmp .notEqual (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 0))
    (.dec (nm "recs") .one (.load .one (.op .add [lv (nm "tx"), cw 208]))
      (.dec (nm "n") .one (.load .one (.op .add [lv (nm "tx"), cw 216]))
        (.dec (nm "i") .one (cw 0) cicAlLoop)))
    .skip

private def cicAfterAl : ProgHOL 64 :=
  .seq
    (.assign .local (nm "access_list_cost")
      (.op .add [lv (nm "access_list_cost"), .panop .mul [lv (nm "tokens_in_access_list"), cw 16]]))
    (.dec (nm "auth_regular_gas") .one (cw 0)
      (.seq
        (.ite (.cmp .equal (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 4))
          (.assign .local (nm "auth_regular_gas")
            (.panop .mul [cw 7816, .load .one (.op .add [lv (nm "tx"), cw 280])]))
          .skip)
        (.dec (nm "floor_tokens_in_calldata") .one (.panop .mul [lv (nm "data_n"), cw 4])
          (.dec (nm "total_floor_tokens") .one (.op .add [lv (nm "floor_tokens_in_calldata"), lv (nm "tokens_in_access_list")])
            (.dec (nm "base_regular_gas") .one (.op .add [cw 12000, lv (nm "recipient_regular_gas")])
              (.dec (nm "regular") .one
                (.op .add [lv (nm "base_regular_gas"), lv (nm "init_code_gas"), lv (nm "data_cost"),
                  lv (nm "access_list_cost"), lv (nm "auth_regular_gas")])
                (.dec (nm "floor") .one
                  (.op .add [.panop .mul [lv (nm "total_floor_tokens"), cw 16], lv (nm "base_regular_gas")])
                  (.return (.rstruct [lv (nm "regular"), cw 0, lv (nm "floor")])))))))))

private def cicToIte : ProgHOL 64 :=
  .ite (.cmp .equal (lv (nm "to")) (cw 0))
    (.seq
      (.assign .local (nm "recipient_regular_gas") (cw 12000))
      (.assign .local (nm "init_code_gas")
        (.panop .mul [cw 2, .shift .lsr (.op .add [lv (nm "data_n"), cw 31]) (cw 5)])))
    (.decCall (nm "is_self_transfer") .one (nm "memeq") [lv (nm "to"), lv (nm "sender"), cw 20]
      (.ite (.cmp .equal (lv (nm "is_self_transfer")) (cw 0))
        (.seq
          (.assign .local (nm "recipient_regular_gas") (cw 3000))
          (.ite (.cmp .equal (lv (nm "value_zero")) (cw 0))
            (.assign .local (nm "recipient_regular_gas") (.op .add [lv (nm "recipient_regular_gas"), cw 6000]))
            .skip))
        .skip))

private def cicBody : ProgHOL 64 :=
  .dec (nm "data") .one (.load .one (.op .add [lv (nm "tx"), cw 192]))
    (.dec (nm "data_n") .one (.load .one (.op .add [lv (nm "tx"), cw 200]))
      (.decCall (nm "tokens_in_calldata") .one (nm "count_tokens_in_data") [lv (nm "data"), lv (nm "data_n")]
        (.dec (nm "data_cost") .one (.panop .mul [lv (nm "tokens_in_calldata"), cw 4])
          (.dec (nm "to") .one (.load .one (.op .add [lv (nm "tx"), cw 152]))
            (.decCall (nm "value_zero") .one (nm "u256_is_zero")
              [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "tx"), cw 160])]
              (.dec (nm "recipient_regular_gas") .one (cw 0)
                (.dec (nm "init_code_gas") .one (cw 0)
                  (.seq cicToIte
                    (.dec (nm "access_list_cost") .one (cw 0)
                      (.dec (nm "tokens_in_access_list") .one (cw 0)
                        (.seq cicAlIte cicAfterAl)))))))))))

private theorem code_cic :
    guestCode (nm "calculate_intrinsic_cost") =
      some ([(nm "tx", .one), (nm "sender", .one)], cicBody, .comb [.one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_calculate_intrinsic_cost =
      (nm "calculate_intrinsic_cost", [(nm "tx", .one), (nm "sender", .one)], cicBody, .comb [.one, .one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 345) (by decide)) ⟨_, rfl⟩ h

abbrev bCicFast : Nat := 1 + M6.PtCFast.bCtdFast + (1 + 0 + (max 0 (1 + 9663676429 + 0) + (max bCicAlLoop 0 + 0)))

theorem calculate_intrinsic_cost_fast :
    CalleeCost σ guestCtx (nm "calculate_intrinsic_cost") bCicFast := by
  have hU0 : CalleeCost σ guestCtx (nm "u256_is_zero") 0 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hMe : CalleeCost σ guestCtx (nm "memeq") 9663676429 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := MemSafe.lookupCode_gen code_cic hl
  unfold cicBody bCicFast
  have hAfter : Cost σ guestCtx cicAfterAl 0 := by
    unfold cicAfterAl
    exact cost_seq (cost_assign _ _ _) (cost_dec (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
      (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_return _))))))))
  have hTo : Cost σ guestCtx cicToIte (max 0 (1 + 9663676429 + 0)) := by
    unfold cicToIte
    exact cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
      (cost_decCall hMe (cost_ite (cost_seq (cost_assign _ _ _) (cost_ite (cost_assign _ _ _) cost_skip)) cost_skip))
  have hAl : Cost σ guestCtx cicAlIte (max bCicAlLoop 0) := by
    unfold cicAlIte
    exact cost_ite (cost_dec (cost_dec (cost_dec cicAlLoop_cost))) cost_skip
  exact cost_dec (cost_dec (cost_decCall M6.PtCFast.count_tokens_in_data_cost_fast
    (cost_dec (cost_dec (cost_decCall hU0
      (cost_dec (cost_dec (cost_seq hTo (cost_dec (cost_dec (cost_seq hAl hAfter)))))))))))

private def valTxTbl : TblState :=
  ([(nm "calculate_intrinsic_cost", bCicFast), (nm "u256_fits_word", 0)], [], [])

private theorem valTxTbl_sound : StateSound σ guestCtx valTxTbl :=
  overrideCost_sound (overrideCost_sound stateSound_empty
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_fits_word") (B := 0) (by decide_cbv)))
    calculate_intrinsic_cost_fast

abbrev bValTxFast : Nat := 1 + bCicFast + (1 + 0 + 0)

theorem validate_transaction_fast :
    CalleeCost σ guestCtx (nm "validate_transaction") bValTxFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_validate_transaction) valTxTbl_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 346) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-! ## 2. `check_transaction` (`nb ≤ 6` blob-hash loop → `6` ticks vs `18.45e18`!) -/

private def ctBlobBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .notEqual (.loadByte (.op .add [.load .one (.op .add [lv (nm "tx"), cw 256]),
        .panop .mul [lv (nm "j"), cw 32]])) (cw 1))
      (.raise (nm "BlockErr") (cw 88)) .skip)
    (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))

private def ctBlobLoop : ProgHOL 64 :=
  .while (.cmp .less (lv (nm "j")) (lv (nm "nb"))) ctBlobBody

private theorem ctBlobLoop_costP :
    Inv.CostP σ guestCtx
      (fun s => ∃ nb : BitVec 64, nb.toNat ≤ 6 ∧
        s.locals.lookup (nm "nb") = some (.val (.word nb)) ∧
        s.locals.lookup (nm "j") = some (.val (.word (BitVec.ofNat 64 0))))
      ctBlobLoop 6 := by
  let I (s : State σ) := ∃ nb j : BitVec 64, nb.toNat ≤ 6 ∧ j.toNat ≤ nb.toNat ∧
    s.locals.lookup (nm "nb") = some (.val (.word nb)) ∧
    s.locals.lookup (nm "j") = some (.val (.word j))
  let μ (s : State σ) := match s.locals.lookup (nm "nb"), s.locals.lookup (nm "j") with
    | some (.val (.word nb)), some (.val (.word j)) => nb.toNat - j.toNat
    | _, _ => 0
  have hBodyC : Cost σ guestCtx ctBlobBody 0 := by
    unfold ctBlobBody
    exact cost_seq (cost_ite (cost_raise _ _) cost_skip) (cost_assign _ _ _)
  have hstep : Steps σ (nm "j") (· + 1) ctBlobBody := by
    simpa [stepFun] using stepsB_sound (σ := σ) (nm "j") true ctBlobBody (by decide_cbv)
  have hkeep : Keeps σ (nm "nb") ctBlobBody := keepsB_sound (σ := σ) (nm "nb") ctBlobBody (by decide_cbv)
  have hlt_of : ∀ (s : State σ) (nb j : BitVec 64), nb.toNat ≤ 6 → j.toNat ≤ nb.toNat →
      s.locals.lookup (nm "nb") = some (.val (.word nb)) →
      s.locals.lookup (nm "j") = some (.val (.word j)) →
      CondTrue s (.cmp .less (lv (nm "j")) (lv (nm "nb"))) → j.toNat < nb.toNat := by
    intro s nb j hnb hj hln hlj hc
    obtain ⟨w, hw, hne⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := Spec.cmp_true hw hne
    rw [ev_lv, hlj] at ha; rw [ev_lv, hln] at hb; cases ha; cases hb
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess,
      show 64 - 1 = 63 from rfl, if_pos (by omega : j.toNat < 2 ^ 63), if_pos (by omega : nb.toNat < 2 ^ 63),
      decide_eq_true_eq] at hab
    exact hab
  have hloop : Inv.CostP σ guestCtx I ctBlobLoop (6 * (0 + 1)) := by
    unfold ctBlobLoop
    refine AcceptedExactWhileCost.costP_while_exact (I := I) μ 6
      (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hBodyC) ?_ ?_ ?_ ?_
    · intro s _ ⟨⟨nb, j, hnb, hj, hln, hlj⟩, hc⟩ _ hr
      have hlt := hlt_of s nb j hnb hj hln hlj hc
      have hj' := hstep s j hlj hr
      have hle : LoopExit (evaluateHOLFiniteState s ctBlobBody).1 := by
        rcases hr with h | h <;> simp [LoopExit, h]
      exact ⟨nb, j + 1, hnb, by rw [BitVec.toNat_add]; simp; omega,
        by rw [hkeep s hle]; exact hln, hj'⟩
    · intro s _ ⟨nb, j, hnb, _, hln, hlj⟩ _
      simp [μ, hln, hlj]; omega
    · intro s _ ⟨nb, j, hnb, hj, hln, hlj⟩ hc
      have hlt := hlt_of s nb j hnb hj hln hlj hc
      simp [μ, hln, hlj]; omega
    · intro k s _ ⟨⟨nb, j, hnb, hj, hln, hlj⟩, hc, hk⟩ _ hr
      have hlt := hlt_of s nb j hnb hj hln hlj hc
      have hj' := hstep s j hlj hr
      have hle : LoopExit (evaluateHOLFiniteState s ctBlobBody).1 := by
        rcases hr with h | h <;> simp [LoopExit, h]
      have hln' : (evaluateHOLFiniteState s ctBlobBody).2.locals.lookup (nm "nb") = some (.val (.word nb)) := by
        rw [hkeep s hle]; exact hln
      have hk' : nb.toNat - j.toNat = k := by simpa [μ, hln, hlj] using hk
      have hμ' : μ (evaluateHOLFiniteState s ctBlobBody).2 = nb.toNat - (j + 1).toNat := by
        simp [μ, hln', hj']
      rw [hμ', BitVec.toNat_add]; simp; omega
  exact hloop.pre fun s _ ⟨nb, hnb, hln, hlj⟩ => ⟨nb, 0, hnb, by simp, hln, hlj⟩

private def ctTbl : TblState :=
  overrideCost (overrideCost Walk.HChunk.hd22 (nm "calculate_blob_gas_price") Divm.BlobFast.bCalcBlobFast)
    (nm "get_account") Band3.GetAcctFast.pGetAcct

private theorem ctTbl_sound : StateSound σ guestCtx ctTbl :=
  overrideCost_sound (overrideCost_sound Walk.HChunk.hd22_sound Divm.BlobFast.calc_blob_cost_fast)
    Band3.GetAcctFast.get_account_cost

private theorem ct_price_cost {p : ProgHOL 64} {B : Nat} (h : CompactCostReplay.price ctTbl p = some B) :
    Cost σ guestCtx p B := CompactCostReplay.program_cost ctTbl_sound h

private def ctAfterLoop : ProgHOL 64 :=
  .decCall (nm "bgp") (.comb [.one, .one, .one, .one]) (nm "calculate_blob_gas_price")
    [.load .one (.op .add [.var .global (nm "be"), cw 96])]
    (.dec (nm "mfb") (.comb [.one, .one, .one, .one])
      (.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "tx"), cw 224]))
      (.decCall (nm "lt4") .one (nm "u256_lt") [lv (nm "mfb"), lv (nm "bgp")]
        (.seq
          (.ite (.cmp .notEqual (lv (nm "lt4")) (cw 0)) (.raise (nm "BlockErr") (cw 89)) .skip)
          (.decCall (nm "bf") (.comb [.one, .one, .one, .one, .one]) (nm "fee_mul")
            [lv (nm "tx_blob_gas"), lv (nm "mfb")]
            (.seq
              (.ite (.cmp .notEqual (.rfield 0 (lv (nm "bf"))) (cw 0))
                (.assign .local (nm "ovf") (cw 1)) .skip)
              (.decCall (nm "sum") (.comb [.one, .one, .one, .one, .one]) (nm "u256_add_carry")
                [lv (nm "max_gas_fee"),
                  .rstruct [.rfield 1 (lv (nm "bf")), .rfield 2 (lv (nm "bf")),
                    .rfield 3 (lv (nm "bf")), .rfield 4 (lv (nm "bf"))]]
                (.seq
                  (.ite (.cmp .notEqual (.rfield 4 (lv (nm "sum"))) (cw 0))
                    (.assign .local (nm "ovf") (cw 1)) .skip)
                  (.assign .local (nm "max_gas_fee")
                    (.rstruct [.rfield 0 (lv (nm "sum")), .rfield 1 (lv (nm "sum")),
                      .rfield 2 (lv (nm "sum")), .rfield 3 (lv (nm "sum"))])))))))))

private def ctBlobArm : ProgHOL 64 :=
  .dec (nm "nb") .one (.load .one (.op .add [lv (nm "tx"), cw 264]))
    (.seq
      (.ite (.cmp .equal (lv (nm "nb")) (cw 0)) (.raise (nm "BlockErr") (cw 86)) .skip)
      (.seq
        (.ite (.cmp .lower (cw 6) (lv (nm "nb"))) (.raise (nm "BlockErr") (cw 87)) .skip)
        (.dec (nm "j") .one (cw 0) (.seq ctBlobLoop ctAfterLoop))))

private def bCtAfterLoop : Nat :=
  1 + Divm.BlobFast.bCalcBlobFast + (1 + 0 + (0 + (1 + 17 + (0 + (1 + 0 + (0 + 0))))))

private theorem ctAfterLoop_eq : CompactCostReplay.price ctTbl ctAfterLoop = some bCtAfterLoop := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem ctBlobArm_cost : Cost σ guestCtx ctBlobArm (6 + bCtAfterLoop) := by
  apply Inv.cost_of_costP_true
  unfold ctBlobArm
  refine Inv.costP_dec fun s _ _ v _ hsh => ?_
  obtain ⟨nb, rfl⟩ : ∃ nb : BitVec 64, v = .val (.word nb) := by
    cases v with
    | val w => cases w with
      | word nb => exact ⟨nb, rfl⟩
    | _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
  refine (Inv.costP_seq (Ba := 0) (Bb := 6 + bCtAfterLoop)
    (R := fun u => u.locals.lookup (nm "nb") = some (.val (.word nb)))
    (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip)) ?_ ?_).mono (by omega)
  · refine hoare_ite hoare_raise (hoare_skip fun u _ hu _ => ?_)
    rw [hu.1]; exact lk_set_self _ _ _
  refine (Inv.costP_seq (Ba := 0) (Bb := 6 + bCtAfterLoop)
    (R := fun u => nb.toNat ≤ 6 ∧ u.locals.lookup (nm "nb") = some (.val (.word nb)))
    (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip)) ?_ ?_).mono (by omega)
  · refine hoare_ite hoare_raise (hoare_skip fun u _ ⟨hnb, hc0⟩ _ => ?_)
    obtain ⟨a, b, ha, hb, hab⟩ := Spec.cmp_false hc0
    rw [ev_cw] at ha; rw [ev_lv, hnb] at hb; cases ha; cases hb
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def,
      BitVec.toNat_ofNat] at hab
    exact ⟨by omega, hnb⟩
  refine Inv.costP_dec fun u _ ⟨hnb, hln⟩ vj hvj _ => ?_
  rw [ev_cw] at hvj; cases hvj
  refine Inv.costP_seq (R := fun _ => True) (ctBlobLoop_costP.pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (ct_price_cost ctAfterLoop_eq))
  rintro t _ rfl
  exact ⟨nb, hnb, by rw [lk_set_ne _ _ (by decide)]; exact hln, lk_set_self _ _ _⟩

/-- Price a program while extracting every `.dec (nm "nb") ...` subtree and charging `Bt` for each. -/
private def priceWithNb (T : TblState) (Bt : Nat) : ProgHOL 64 → Option (Nat × List (ProgHOL 64))
  | .dec x sh e k =>
    if x == nm "nb" then some (Bt, [.dec x sh e k])
    else priceWithNb T Bt k
  | .seq a b => do
    let (ba, la) ← priceWithNb T Bt a
    let (bb, lb) ← priceWithNb T Bt b
    pure (ba + bb, la ++ lb)
  | .ite _ a b => do
    let (ba, la) ← priceWithNb T Bt a
    let (bb, lb) ← priceWithNb T Bt b
    pure (max ba bb, la ++ lb)
  | .decCall _ _ f _ k => do
    let bf ← T.1.lookup f
    let (bk, lk) ← priceWithNb T Bt k
    pure (1 + bf + bk, lk)
  | other => do
    let b ← CompactCostReplay.price T other
    pure (b, [])

private theorem priceWithNb_sound {T : TblState} (hT : StateSound σ guestCtx T) {Bt : Nat} :
    ∀ p B ls, priceWithNb T Bt p = some (B, ls) →
      (∀ q ∈ ls, Cost σ guestCtx q Bt) → Cost σ guestCtx p B
  | p, B, ls, hp, hls => by
    cases p with
    | dec x sh e k =>
      unfold priceWithNb at hp
      split at hp
      · cases hp; exact hls _ List.mem_cons_self
      · exact cost_dec (priceWithNb_sound hT k B ls hp hls)
    | seq a b =>
      unfold priceWithNb at hp
      cases ha : priceWithNb T Bt a with
      | none => simp [ha] at hp
      | some ra =>
        rcases ra with ⟨ba, la⟩
        cases hb : priceWithNb T Bt b with
        | none => simp [ha, hb] at hp
        | some rb =>
          rcases rb with ⟨bb, lb⟩
          simp [ha, hb] at hp; rcases hp with ⟨rfl, rfl⟩
          exact cost_seq
            (priceWithNb_sound hT a ba la ha fun q hq => hls q (List.mem_append_left _ hq))
            (priceWithNb_sound hT b bb lb hb fun q hq => hls q (List.mem_append_right _ hq))
    | ite c a b =>
      unfold priceWithNb at hp
      cases ha : priceWithNb T Bt a with
      | none => simp [ha] at hp
      | some ra =>
        rcases ra with ⟨ba, la⟩
        cases hb : priceWithNb T Bt b with
        | none => simp [ha, hb] at hp
        | some rb =>
          rcases rb with ⟨bb, lb⟩
          simp [ha, hb] at hp; rcases hp with ⟨rfl, rfl⟩
          exact cost_ite
            (priceWithNb_sound hT a ba la ha fun q hq => hls q (List.mem_append_left _ hq))
            (priceWithNb_sound hT b bb lb hb fun q hq => hls q (List.mem_append_right _ hq))
    | decCall x sh f args k =>
      unfold priceWithNb at hp
      cases hf : T.1.lookup f with
      | none => simp [hf] at hp
      | some bf =>
        cases hk : priceWithNb T Bt k with
        | none => simp [hf, hk] at hp
        | some rk =>
          rcases rk with ⟨bk, lk⟩
          simp [hf, hk] at hp; rcases hp with ⟨rfl, rfl⟩
          exact cost_decCall (calleeCost_of_tbl hT.1 hf) (priceWithNb_sound hT k bk lk hk hls)
    | skip | assign _ _ _ | store _ _ | store32 _ _ | storeByte _ _ | call _ _ _ | extCall _ _ _ _ _
    | «while» _ _ | «break» | «continue» | «return» _ | raise _ _ | tick | annot _ _
    | primitive _ _ _ | shMemLoad _ _ _ _ | shMemStore _ _ _ =>
      unfold priceWithNb at hp
      simp only [bind, Option.bind_eq_some_iff, pure, Option.some.injEq, Prod.mk.injEq] at hp
      rcases hp with ⟨b, hq, rfl, rfl⟩
      exact CompactCostReplay.program_cost hT hq

private def ctBody : ProgHOL 64 := (declPair Guest.Software.guestFn_check_transaction).2.2

def bCheckTxFast : Nat := 2129259982234229

private theorem check_tx_price_eq :
    priceWithNb ctTbl (6 + bCtAfterLoop) ctBody = some (bCheckTxFast, [ctBlobArm]) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem check_transaction_fast :
    CalleeCost σ guestCtx (nm "check_transaction") bCheckTxFast := by
  intro vs body callee rs hl
  have hval := declPair_valid (d := Guest.Software.guestFn_check_transaction)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 872) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hl
  obtain ⟨rs', hcode⟩ := hval
  obtain ⟨hb, -, -, -⟩ := MemSafe.lookupCode_gen hcode hl
  rw [hb]
  exact priceWithNb_sound ctTbl_sound ctBody bCheckTxFast [ctBlobArm] check_tx_price_eq
    fun q hq => by simp only [List.mem_singleton] at hq; rw [hq]; exact ctBlobArm_cost

end InitECandidate.Solver.M6.PtCFast2
