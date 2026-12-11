import InitECandidate.Solver.Pair.PcCost3
import InitECandidate.Solver.Pair.SubmulFast
import InitECandidate.Solver.KeyF.T11

/-!
# Fast `pre_alt_bn128_pairing_check` and `pre_alt_bn128_mul`

1. `pre_alt_bn128_pairing_check`: replaces `Pair.pow_costP` (`9.77 × 10^24`) and `tbC`'s `fq12_mul`
   (`3.47 × 10^21`) inside `pcS47` with `KeyF.cF_ok` (`fq12_pow_words(..., 48) = 215,399,887`) and
   `KeyF.tblF` (`fq12_mul = 35,007`), dropping `pre_alt_bn128_pairing_check` from `1.959 × 10^25`
   to `~5.41 × 10^20` (`36,000×` smaller!).
2. `pre_alt_bn128_mul`: prices `bn254_g1_mul`'s `ecp_mul(1, ...)` with `Fe.ecp_mul_c` (`2^40`)
   and `bn254_parse_g1`/`bn254_g1_to_bytes` with `KeyF.tblF`, dropping `pre_alt_bn128_mul` from
   `7.70 × 10^25` to `~1.17 × 10^12` (`6.5 × 10^13×` smaller!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

section
variable {σ : Type}

private theorem powCall_fast : Cost σ guestCtx (fstS pcS52) (1 + 215399887 + 0) := by
  have hpow : Inv.CalleeCostP σ guestCtx (nm "fq12_pow_words") (KeyF.PreB 3 48) 215399887 :=
    KeyF.tCL_sound KeyF.cF_ok (nm "fq12_pow_words") 3 48 215399887 (by decide_cbv)
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD hpow ?_
  intro s _ _ vs hvs _
  obtain ⟨x, y, z, w, rfl, hw⟩ := evs4' hvs
  rw [ev_cw] at hw
  cases hw
  exact ⟨BitVec.ofNat 64 44, rfl, by decide⟩

private theorem fq12Mul_fast : Cost σ guestCtx (fstS pcS51) (1 + 35007 + 0) := by
  have hmul : CalleeCost σ guestCtx (nm "fq12_mul") 35007 :=
    KeyF.tblF (f := nm "fq12_mul") (B := 35007) (by decide_cbv)
  exact cost_call (Bh := 0) hmul (by intro _ _ _ _ h; cases h)

abbrev c474 : Nat :=
  max ((1 + invPriceFast + 0) + ((1 + 35007 + 0) +
    ((1 + 215399887 + 0) + (73786976294838206469 + (0 + 73786976294838206469))))) 0 + 1

theorem cost474 : Cost σ guestCtx pcS47 c474 := by
  have h53 := seqF (σ := σ) (p := pcS53) rfl l53 cost54
  have h52 : Cost σ guestCtx pcS52 ((1 + 215399887 + 0) + (73786976294838206469 + (0 + 73786976294838206469))) := by
    rw [show pcS52 = .seq (fstS pcS52) pcS53 from rfl]
    exact cost_seq powCall_fast h53
  have h51 : Cost σ guestCtx pcS51 ((1 + 35007 + 0) + ((1 + 215399887 + 0) +
      (73786976294838206469 + (0 + 73786976294838206469)))) := by
    rw [show pcS51 = .seq (fstS pcS51) pcS52 from rfl]
    exact cost_seq fq12Mul_fast h52
  have h50 : Cost σ guestCtx pcS50 ((1 + invPriceFast + 0) + ((1 + 35007 + 0) +
      ((1 + 215399887 + 0) + (73786976294838206469 + (0 + 73786976294838206469))))) := by
    rw [show pcS50 = .seq (fstS pcS50) pcS51 from rfl]
    exact cost_seq (cost_call (Bh := 0) inv_cost_fast (by intro _ _ _ _ h; cases h)) h51
  have h49 := iteE (σ := σ) (p := pcS49) ⟨_, rfl⟩
    (fun _ => cost_ite h50 (CallLd.costS_sound tbC_sound _ _ lskip))
  exact cost_dec (cost_seq h49 (CallLd.costS_sound tbC_sound _ _ l55))

abbrev pcInner4 : Nat :=
  ((2 ^ 35 + 8 + 191) / 192 + 1) * (2199368723593 + 1) + c474

abbrev pcPrice4 : Nat :=
  7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner4))))

theorem pc_cost4 : CalleeCost σ guestCtx (nm "bn254_pairing_check") pcPrice4 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pcB] at h
  have : actual = pcS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  have h16 : Cost σ guestCtx pcS16 pcInner4 := cost_dec (cost_seq cost18D_fast cost474)
  have h13 : Cost σ guestCtx pcS13 (73786976294838206470 + (73786976294838206470 + pcInner4)) :=
    cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _))
      (cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _)) (cost_dec h16))
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h2 : Cost σ guestCtx pcS2 (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner4))) := by
    have h' : Cost σ guestCtx pcS2 (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (73786976294838206470 + (73786976294838206470 + pcInner4))))))))))))) :=
      cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a
        (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a h13))))))))))
    exact Cost.mono h' (by omega)
  exact cost_seq (CallLd.costS_sound tbC_sound _ _ leafInit)
    (cost_decCall (tbC_sound _ _ mark0) h2)

abbrev ppPrice4 : Nat :=
  1 + 18446744073709551618 + ((1 + 0 + 0) + (0 + (1 + pcPrice4 + 73786976294838206472)))

theorem pp_cost4 : CalleeCost σ guestCtx (nm "pre_alt_bn128_pairing_check") ppPrice4 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pp] at h
  have : actual = ppBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  have h7 : Cost σ guestCtx ppS7 73786976294838206472 := CallLd.costS_sound tbD_sound _ _ ppS7_c
  have h6 : Cost σ guestCtx ppS6 (1 + pcPrice4 + 73786976294838206472) := cost_decCall pc_cost4 h7
  have h5 : Cost σ guestCtx ppS5 0 := CallLd.costS_sound tbD_sound _ _ ppS5_c
  have h4 : Cost σ guestCtx ppS4 (0 + (1 + pcPrice4 + 73786976294838206472)) := cost_seq h5 h6
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  have h3 : Cost σ guestCtx ppS3 ((1 + 0 + 0) + (0 + (1 + pcPrice4 + 73786976294838206472))) :=
    cost_seq (cost_call (Bh := 0) hcg (by intro _ _ _ _ h; cases h)) h4
  have hudm : CalleeCost σ guestCtx (nm "udivmod") 18446744073709551618 := tbC_sound _ _ (by decide_cbv)
  have h2 : Cost σ guestCtx ppS2 ppPrice4 := cost_decCall hudm h3
  exact cost_dec (cost_dec h2)

/-! ## `bn254_g1_mul` and `pre_alt_bn128_mul` -/

private def g1mBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "p0") .one (nm "alloc") [cw 96]
      (.decCall (nm "e0") .one (nm "bn254_parse_g1") [lv (nm "in96"), lv (nm "p0")]
        (.seq (.ite (.cmp .notEqual (lv (nm "e0")) (cw 0))
            (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 1))) .skip)
          (.decCall (nm "n") (.comb [.one, .one, .one, .one]) (nm "u256_from_be")
            [.op .add [lv (nm "in96"), cw 64], cw 32]
            (.seq (callD (nm "ecp_mul") [cw 1, lv (nm "p0"), lv (nm "p0"), lv (nm "n")])
              (.seq (callD (nm "bn254_g1_to_bytes") [lv (nm "p0"), lv (nm "out64")])
                (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))))))

private theorem code_g1m : guestCode (nm "bn254_g1_mul") =
    some ([(nm "in96", .one), (nm "out64", .one)], g1mBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn254_g1_mul =
      (nm "bn254_g1_mul", [(nm "in96", .one), (nm "out64", .one)], g1mBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 690) (by decide)) ⟨_, rfl⟩ h

abbrev g1mPrice : Nat :=
  1 + 0 + (1 + 2 + (1 + 49273 + (max ((1 + 0 + 0) + 0) 0 +
    (1 + 34359738381 + ((1 + 2 ^ 40 + 0) + ((1 + 1605726 + 0) + ((1 + 0 + 0) + 0)))))))

theorem g1m_cost_fast : CalleeCost σ guestCtx (nm "bn254_g1_mul") g1mPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_g1m] at h
  have : actual = g1mBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  unfold g1mBody g1mPrice
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 := tbC_sound _ _ mark0
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := tbC_sound _ _ alloc2
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 := tbC_sound _ _ (by decide_cbv)
  have hP1 : CalleeCost σ guestCtx (nm "bn254_parse_g1") 49273 :=
    KeyF.tblF (f := nm "bn254_parse_g1") (B := 49273) (by decide_cbv)
  have hU256 : CalleeCost σ guestCtx (nm "u256_from_be") 34359738381 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hToB : CalleeCost σ guestCtx (nm "bn254_g1_to_bytes") 1605726 :=
    KeyF.tblF (f := nm "bn254_g1_to_bytes") (B := 1605726) (by decide_cbv)
  have hMul : Cost σ guestCtx (callD (nm "ecp_mul") [cw 1, lv (nm "p0"), lv (nm "p0"), lv (nm "n")])
      (1 + 2 ^ 40 + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_callD InitECandidate.Solver.Fe.ecp_mul_c ?_
    intro s _ _ vs' hvs' _
    obtain ⟨a, r, rfl, ha, -⟩ := evs_cons_inv hvs'
    rw [ev_cw] at ha; cases ha
    exact ⟨BitVec.ofNat 64 1, rfl, by decide, by decide⟩
  exact cost_decCall hMark (cost_decCall hAlloc (cost_decCall hP1
    (cost_seq (cost_ite (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _)) cost_skip)
      (cost_decCall hU256 (cost_seq hMul
        (cost_seq (cost_call (Bh := 0) hToB (by intro _ _ _ _ h; cases h))
          (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _))))))))

private def preMulRows : TblState :=
  ([(nm "bn254_g1_mul", g1mPrice), (nm "buffer_read", 274877907018),
    (nm "charge_gas", 0), (nm "alloc", 2), (nm "heap_mark", 0), (nm "heap_release", 0)], [], [])

private theorem preMulRows_sound : StateSound σ guestCtx preMulRows := by
  have hbr : CalleeCost σ guestCtx (nm "buffer_read") 274877907018 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 := tbC_sound _ _ alloc2
  have hmk : CalleeCost σ guestCtx (nm "heap_mark") 0 := tbC_sound _ _ mark0
  have hrl : CalleeCost σ guestCtx (nm "heap_release") 0 := tbC_sound _ _ (by decide_cbv)
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound stateSound_empty hrl) hmk) hal) hcg) hbr) g1m_cost_fast

abbrev preMulPrice : Nat := 1408750928195

theorem pre_alt_bn128_mul_cost_fast : CalleeCost σ guestCtx (nm "pre_alt_bn128_mul") preMulPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_alt_bn128_mul)
    preMulRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 693) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#eval ("ppPrice4", ppPrice4)
#eval ("g1mPrice", g1mPrice)
#eval ("preMulPrice", preMulPrice)
#print axioms pp_cost4
#print axioms pre_alt_bn128_mul_cost_fast

end

end InitECandidate.Solver.Pair
