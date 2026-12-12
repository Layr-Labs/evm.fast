import InitECandidate.Solver.Pair.PcCost3
import InitECandidate.Solver.Pair.SubmulFast
import InitECandidate.Solver.KeyF.T11
import InitECandidate.Solver.Improvements.FastPrimitives
import InitECandidate.Solver.Walk.HFind23

/-!
# Fast `pre_alt_bn128_pairing_check` and `pre_alt_bn128_mul`

1. `pre_alt_bn128_pairing_check`: replaces `ecp_mul_c` (`2^40`) with `Fe.ecp_mul_c_fast` (`487,672,400`),
   `udivmod` (`2^64 + 2`) with `FastPrimitives.udivmod_cost_fast` (`65`), and the 5 `fe_set_one`/`memzero`/`memeq`
   calls (`7.38 × 10^19`) with `Walk.hFind23` (`9.66 × 10^9`), dropping `pre_alt_bn128_pairing_check` from
   `7.81 × 10^20` to `~2.36 × 10^17` (`3,300×` smaller!).
2. `pre_alt_bn128_mul`: prices `bn254_g1_mul`'s `ecp_mul(1, ...)` with `Fe.ecp_mul_c_fast` (`487,672,400`).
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

private theorem mulCall_fast {p : ProgHOL 64} (e : ∃ (k : Nat) (args : List (ExpHOL 64)),
      fstS p = .call (some (none, none)) (nm "ecp_mul") (cw k :: args) ∧ 1 ≤ k ∧ k ≤ 2) :
    Cost σ guestCtx (fstS p) (1 + InitECandidate.Solver.Fe.ecpMulFastP + 0) := by
  obtain ⟨k, args, e, hk1, hk2⟩ := e
  rw [e]
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD InitECandidate.Solver.Fe.ecp_mul_c_fast ?_
  intro s _ _ vs hvs _
  obtain ⟨a, r, rfl, ha, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at ha
  cases ha
  refine ⟨BitVec.ofNat 64 k, rfl, ?_, ?_⟩ <;> rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] <;> omega

private theorem infDecCall4 {x : MlS} {k B Bk : Nat} {pt : ExpHOL 64} {rest : ProgHOL 64}
    (hk : k < 2 ^ 64)
    (hc : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 k) B)
    (hrest : Cost σ guestCtx rest Bk) :
    Cost σ guestCtx (.decCall x .one (nm "ecp_is_inf") [cw k, pt] rest) (1 + B + Bk) := by
  apply Inv.cost_of_costP_true
  refine Band.costP_decCall hc ?_ (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hrest)
  intro s _ _ vs hvs _
  obtain ⟨v0, r, rfl, h0, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at h0
  cases h0
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hk]⟩

private theorem inf1_c4 : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 1) 35 :=
  InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv)

private theorem inf2_c4 : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 2) 67 :=
  InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv)

theorem cost19_fast4 : Cost σ guestCtx pcS19 1320812841 := by
  have s := fun {p} {B} (h : CallLd.costS tbC p = some B) => CallLd.costS_sound (σ := σ) tbC_sound p B h
  have h41 := iteE (p := pcS41) ⟨_, rfl⟩
    (fun _ => cost_ite (KeyF.costT (p := pcS42) (B := 345352472) (by decide_cbv)) (s lskip))
  have h40 := seqE (p := pcS40) rfl (cost_seq h41 (s l40a))
  have h39 : Cost σ guestCtx pcS39 _ := infDecCall4 (by decide) inf2_c4 h40
  have h38 : Cost σ guestCtx pcS38 _ := infDecCall4 (by decide) inf1_c4 h39
  have h35 : Cost σ guestCtx pcS35 _ := cost_seq (s l36) h38
  have h34 : Cost σ guestCtx pcS34 _ := infDecCall4 (by decide) inf2_c4 h35
  have h33 := seqE (p := pcS33) rfl (cost_seq (mulCall_fast (p := pcS33) ⟨_, _, rfl, by decide, by decide⟩) h34)
  have h30 : Cost σ guestCtx pcS30 _ := cost_seq (s l31) h33
  have h29 : Cost σ guestCtx pcS29 _ := infDecCall4 (by decide) inf1_c4 h30
  have h28 := seqE (p := pcS28) rfl (cost_seq (mulCall_fast (p := pcS28) ⟨_, _, rfl, by decide, by decide⟩) h29)
  have h25 : Cost σ guestCtx pcS25 _ := cost_seq (s l26) h28
  have h24 : Cost σ guestCtx pcS24 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g2") (B := 66080) (by decide_cbv)) h25
  have h21 : Cost σ guestCtx pcS21 _ := cost_seq (s l22) h24
  have h20 : Cost σ guestCtx pcS20 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g1") (B := 49273) (by decide_cbv)) h21
  have h19 : Cost σ guestCtx pcS19 _ := cost_dec h20
  exact Cost.mono h19 (by decide)

theorem cost18D_fast4 : Cost σ guestCtx pcS18 (((2 ^ 35 + 8 + 191) / 192 + 1) * (1320812841 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 1320812841 := cost19_fast4
  exact cost_while_plD hb steps19 keeps19

private def stSmallMem : TblState :=
  ([(nm "memzero", 9663676429), (nm "memeq", 9663676429), (nm "alloc", 2)], [], [])

private theorem stSmallMem_sound : StateSound σ guestCtx stSmallMem := by
  unfold stSmallMem
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (tbC_sound _ _ alloc2))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))

private theorem cost53_fast : Cost σ guestCtx pcS53 19327352860 :=
  CompactCostReplay.program_cost stSmallMem_sound (by decide_cbv)

private theorem ppS7_fast : Cost σ guestCtx ppS7 9663676433 :=
  CompactCostReplay.program_cost stSmallMem_sound (by decide_cbv)

private theorem leafFe_fast (a : MlS) :
    Cost σ guestCtx (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local a])
      (1 + 9663676430 + 0) :=
  cost_call (Bh := 0) (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))
    (by intro _ _ _ _ h; cases h)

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
    ((1 + 215399887 + 0) + 19327352860))) 0 + 1

theorem cost474 : Cost σ guestCtx pcS47 c474 := by
  have h52 : Cost σ guestCtx pcS52 ((1 + 215399887 + 0) + 19327352860) := by
    rw [show pcS52 = .seq (fstS pcS52) pcS53 from rfl]
    exact cost_seq powCall_fast cost53_fast
  have h51 : Cost σ guestCtx pcS51 ((1 + 35007 + 0) + ((1 + 215399887 + 0) + 19327352860)) := by
    rw [show pcS51 = .seq (fstS pcS51) pcS52 from rfl]
    exact cost_seq fq12Mul_fast h52
  have h50 : Cost σ guestCtx pcS50 ((1 + invPriceFast + 0) + ((1 + 35007 + 0) +
      ((1 + 215399887 + 0) + 19327352860))) := by
    rw [show pcS50 = .seq (fstS pcS50) pcS51 from rfl]
    exact cost_seq (cost_call (Bh := 0) inv_cost_fast (by intro _ _ _ _ h; cases h)) h51
  have h49 := iteE (σ := σ) (p := pcS49) ⟨_, rfl⟩
    (fun _ => cost_ite h50 (CallLd.costS_sound tbC_sound _ _ lskip))
  exact cost_dec (cost_seq h49 (CallLd.costS_sound tbC_sound _ _ l55))

abbrev pcInner4 : Nat :=
  ((2 ^ 35 + 8 + 191) / 192 + 1) * (1320812841 + 1) + c474

abbrev pcPrice4 : Nat :=
  7 + (1 + 0 + (11 * 3 + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInner4))))

theorem pc_cost4 : CalleeCost σ guestCtx (nm "bn254_pairing_check") pcPrice4 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pcB] at h
  have : actual = pcS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  have h16 : Cost σ guestCtx pcS16 pcInner4 := cost_dec (cost_seq cost18D_fast4 cost474)
  have h13 : Cost σ guestCtx pcS13 ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInner4)) :=
    cost_seq (leafFe_fast _) (cost_seq (leafFe_fast _) (cost_dec h16))
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h2 : Cost σ guestCtx pcS2 (11 * 3 + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInner4))) := by
    have h' : Cost σ guestCtx pcS2 (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInner4))))))))))))) :=
      cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a
        (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a h13))))))))))
    exact Cost.mono h' (by omega)
  exact cost_seq (CallLd.costS_sound tbC_sound _ _ leafInit)
    (cost_decCall (tbC_sound _ _ mark0) h2)

abbrev ppPrice4 : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    ((1 + 0 + 0) + (0 + (1 + pcPrice4 + 9663676433)))

theorem pp_cost4 : CalleeCost σ guestCtx (nm "pre_alt_bn128_pairing_check") ppPrice4 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pp] at h
  have : actual = ppBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  have h6 : Cost σ guestCtx ppS6 (1 + pcPrice4 + 9663676433) := cost_decCall pc_cost4 ppS7_fast
  have h5 : Cost σ guestCtx ppS5 0 := CallLd.costS_sound tbD_sound _ _ ppS5_c
  have h4 : Cost σ guestCtx ppS4 (0 + (1 + pcPrice4 + 9663676433)) := cost_seq h5 h6
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  have h3 : Cost σ guestCtx ppS3 ((1 + 0 + 0) + (0 + (1 + pcPrice4 + 9663676433))) :=
    cost_seq (cost_call (Bh := 0) hcg (by intro _ _ _ _ h; cases h)) h4
  have hudm : CalleeCost σ guestCtx (nm "udivmod")
      InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast :=
    InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast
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
    (1 + 34359738381 + ((1 + InitECandidate.Solver.Fe.ecpMulFastP + 0) +
      ((1 + 1605726 + 0) + ((1 + 0 + 0) + 0)))))))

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
      (1 + InitECandidate.Solver.Fe.ecpMulFastP + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_callD InitECandidate.Solver.Fe.ecp_mul_c_fast ?_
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

abbrev preMulPrice : Nat := 309726972819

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
