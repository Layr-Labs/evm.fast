import InitECandidate.Solver.Pair.PcCost4

/-!
# Fast `bn254_g1_add` and `pre_alt_bn128_add` via `Fe.ecp_add_k`

`bn254_g1_add` calls `ecp_add(1, p0, p0, p1)` with `fld = 1 ≤ 2`, so `Fe.ecp_add_k` (`1,311,881`)
replaces the unconditional `ecp_add` price, dropping `pre_alt_bn128_add` from `1.848 × 10^23` to
`2.749 × 10^11` (`6.7 × 10^11×` smaller).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

section
variable {σ : Type}

private def g1aBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "p0") .one (nm "alloc") [cw 96]
      (.decCall (nm "p1") .one (nm "alloc") [cw 96]
        (.decCall (nm "e0") .one (nm "bn254_parse_g1") [lv (nm "in128"), lv (nm "p0")]
          (.seq (.ite (.cmp .notEqual (lv (nm "e0")) (cw 0))
              (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 1))) .skip)
            (.decCall (nm "e1") .one (nm "bn254_parse_g1") [.op .add [lv (nm "in128"), cw 64], lv (nm "p1")]
              (.seq (.ite (.cmp .notEqual (lv (nm "e1")) (cw 0))
                  (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 1))) .skip)
                (.seq (callD (nm "ecp_add") [cw 1, lv (nm "p0"), lv (nm "p0"), lv (nm "p1")])
                  (.seq (callD (nm "bn254_g1_to_bytes") [lv (nm "p0"), lv (nm "out64")])
                    (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))))))))

private theorem code_g1a : guestCode (nm "bn254_g1_add") =
    some ([(nm "in128", .one), (nm "out64", .one)], g1aBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn254_g1_add =
      (nm "bn254_g1_add", [(nm "in128", .one), (nm "out64", .one)], g1aBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 689) (by decide)) ⟨_, rfl⟩ h

abbrev g1aPrice : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (1 + 49273 + (max ((1 + 0 + 0) + 0) 0 +
    (1 + 49273 + (max ((1 + 0 + 0) + 0) 0 +
      ((1 + 1311881 + 0) + ((1 + 1605726 + 0) + ((1 + 0 + 0) + 0)))))))))

theorem g1a_cost_fast : CalleeCost σ guestCtx (nm "bn254_g1_add") g1aPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_g1a] at h
  have : actual = g1aBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  unfold g1aBody g1aPrice
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hP1 : CalleeCost σ guestCtx (nm "bn254_parse_g1") 49273 :=
    KeyF.tblF (f := nm "bn254_parse_g1") (B := 49273) (by decide_cbv)
  have hToB : CalleeCost σ guestCtx (nm "bn254_g1_to_bytes") 1605726 :=
    KeyF.tblF (f := nm "bn254_g1_to_bytes") (B := 1605726) (by decide_cbv)
  have hAdd : Cost σ guestCtx (callD (nm "ecp_add") [cw 1, lv (nm "p0"), lv (nm "p0"), lv (nm "p1")])
      (1 + 1311881 + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_callD InitECandidate.Solver.Fe.ecp_add_k ?_
    intro s _ _ vs' hvs' _
    obtain ⟨a, r, rfl, ha, -⟩ := evs_cons_inv hvs'
    rw [ev_cw] at ha; cases ha
    exact ⟨BitVec.ofNat 64 1, rfl, by decide, by decide⟩
  exact cost_decCall hMark (cost_decCall hAlloc (cost_decCall hAlloc (cost_decCall hP1
    (cost_seq (cost_ite (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _)) cost_skip)
      (cost_decCall hP1
        (cost_seq (cost_ite (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _)) cost_skip)
          (cost_seq hAdd
            (cost_seq (cost_call (Bh := 0) hToB (by intro _ _ _ _ h; cases h))
              (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _))))))))))

private def preAddRows : TblState :=
  ([(nm "bn254_g1_add", g1aPrice), (nm "buffer_read", 274877907018),
    (nm "charge_gas", 0), (nm "alloc", 2), (nm "heap_mark", 0), (nm "heap_release", 0)], [], [])

private theorem preAddRows_sound : StateSound σ guestCtx preAddRows := by
  have hbr : CalleeCost σ guestCtx (nm "buffer_read") 274877907018 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hmk : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hrl : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound stateSound_empty hrl) hmk) hal) hcg) hbr) g1a_cost_fast

abbrev preAddPrice : Nat := 274880923196

theorem pre_alt_bn128_add_cost_fast : CalleeCost σ guestCtx (nm "pre_alt_bn128_add") preAddPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_alt_bn128_add)
    preAddRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 692) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#eval ("g1aPrice", g1aPrice)
#eval ("preAddPrice", preAddPrice)
#print axioms pre_alt_bn128_add_cost_fast

end

end InitECandidate.Solver.Pair
