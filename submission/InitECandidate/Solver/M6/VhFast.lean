import InitECandidate.Solver.PayloadDecoder.EarlyExitLoop
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Rlp.TwFast16
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast `decode_header` (`M6/VhFast.lean`)

1. `hdr_word_field`: guarded by `if 8 <+ f.1 { raise HdrErr 4 }`, so its loop runs at most
   8 iterations (`9` ticks instead of `2^64 + 1`!), dropping `hdr_word_field` from `18.45e18` to `76`!
2. `decode_header`: replayed over `Rlp.TwFast16.rdf_callee_ord` (`715.4B`),
   `PayloadDecoder.FastRlpOrd.ls_callee_ord` (`743.3B`), `hdr_word_field` (`76`), and `Walk.hFind23`
   drops `decode_header` from `1.29e20` to `~1.53T`!
3. Combined with `Tight.KeccakFast.keccak256_cost_fast` (`50.8B`), `Vh.B1` drops from
   `3.28 × 10^21` to `~1.58T` (**`2 billion×` drop**), saving **`0.841 × 10^24`**!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.VhFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `hdr_uint_field`, `hdr_bytes_field`, `hdr_raw_field`, `hdr_u256_field` from `Walk.hFind23` -/

private def hdrSeedPairs : List (MlS × Nat) :=
  [(nm "rlp_item", InitECandidate.Solver.Rlp.TwFast16.bRiOrd),
   (nm "u256_from_be", 34359738381),
   (nm "alloc", 2)]

private theorem hdrSeed_sound : StateSound σ guestCtx (hdrSeedPairs, [], []) := by
  have h0 : StateSound σ guestCtx ([], [], []) := stateSound_empty
  have hri : CalleeCost σ guestCtx (nm "rlp_item") InitECandidate.Solver.Rlp.TwFast16.bRiOrd :=
    InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord
  have hu256 : CalleeCost σ guestCtx (nm "u256_from_be") 34359738381 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have halloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound h0 halloc) hu256) hri

abbrev bHdrUint : Nat := 1 + InitECandidate.Solver.Rlp.TwFast16.bRiOrd
theorem hdr_uint_cost : CalleeCost σ guestCtx (nm "hdr_uint_field") bHdrUint :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_hdr_uint_field) hdrSeed_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 222) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

abbrev bHdrBytes : Nat := 1 + InitECandidate.Solver.Rlp.TwFast16.bRiOrd
theorem hdr_bytes_cost : CalleeCost σ guestCtx (nm "hdr_bytes_field") bHdrBytes :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_hdr_bytes_field) hdrSeed_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 225) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

abbrev bHdrRaw : Nat := 1 + InitECandidate.Solver.Rlp.TwFast16.bRiOrd
theorem hdr_raw_cost : CalleeCost σ guestCtx (nm "hdr_raw_field") bHdrRaw :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_hdr_raw_field) hdrSeed_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 226) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

abbrev bHdrU256 : Nat := 1 + bHdrUint + (1 + 34359738381)
theorem hdr_u256_cost : CalleeCost σ guestCtx (nm "hdr_u256_field") bHdrU256 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_hdr_u256_field)
    (overrideCost_sound hdrSeed_sound hdr_uint_cost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 224) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-! ## 2. `hdr_word_field`: `8`-iteration loop (`76` ticks vs `18.45e18`!) -/

private def hwfLoopBody : ProgHOL 64 :=
  .seq (.assign .local (nm "v") (.op .or [.shift .lsl (lv (nm "v")) (cw 8),
      .loadByte (.op .add [.rfield 0 (lv (nm "f")), lv (nm "j")])]))
    (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))

private def hwfBody : ProgHOL 64 :=
  .decCall (nm "f") (.comb [.one, .one]) (nm "hdr_uint_field") [lv (nm "arr"), lv (nm "i"), cw 0]
    (.seq (.ite (.cmp .lower (cw 8) (.rfield 1 (lv (nm "f")))) (.raise (nm "HdrErr") (cw 4)) .skip)
      (.dec (nm "v") .one (cw 0)
        (.dec (nm "j") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "j")) (.rfield 1 (lv (nm "f")))) hwfLoopBody)
            (.return (lv (nm "v")))))))

private theorem code_hdr_word_field :
    guestCode (nm "hdr_word_field") = some ([(nm "arr", .one), (nm "i", .one)], hwfBody, .one) := by
  have hm := List.getElem_mem (l := Guest.Software.guestAst) (n := 223) (by decide)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

abbrev bHdrWord : Nat := 1 + bHdrUint + (0 + ((8 + 1) * (0 + 1) + 0))

theorem hdr_word_cost : CalleeCost σ guestCtx (nm "hdr_word_field") bHdrWord := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_hdr_word_field hl
  apply Inv.cost_of_costP_true
  unfold hwfBody bHdrWord
  refine InitECandidate.Solver.Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hdr_uint_cost) (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ _ _ _ _ vf st _ _ hsh
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
  match ws, hws with
  | [f0, f1], _ =>
  let s1 := setVarHOLFinite (nm "f") (wv [f0, f1]) { st with locals := s.locals }
  have hf1 : s1.locals.lookup (nm "f") = some (wv [f0, f1]) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t = s1 ∧ f1.toNat ≤ 8)
    (Inv.costP_of_cost ((cost_ite (cost_raise _ _) cost_skip).mono (by omega))) ?_ ?_
  · refine hoare_ite hoare_raise
      (hoare_skip fun t _ ⟨ht, hc0⟩ _ => ?_)
    subst ht
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_cw] at ha; rw [ev_rfield (show ev s1 (lv (nm "f")) = some (wv [f0, f1]) from hf1) 1] at hb
    cases ha; cases hb
    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hab
    exact ⟨rfl, by omega⟩
  · refine Inv.costP_dec fun t _ ⟨ht, hf8⟩ _ _ _ => ?_
    subst ht
    refine Inv.costP_dec fun t1 _ ht1 _ _ _ => ?_
    subst ht1
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    have hbody : Cost σ guestCtx hwfLoopBody 0 := by
      unfold hwfLoopBody; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
    refine Inv.CostP.pre
      (BmiUnsignedCap.costP_while_inc_bounded (i := nm "j") (C := 8)
        (I := fun u => u.locals.lookup (nm "f") = some (wv [f0, f1]))
        (fun u hu => ⟨f1, ev_rfield (show ev u (lv (nm "f")) = some (wv [f0, f1]) from hu) 1, hf8⟩)
        (fun _ h => h) (Inv.costP_of_cost hbody)
        (fun u _ ⟨hu, _⟩ _ hr => (keepsB_sound _ _ (by decide) u (Or.inl hr)).trans hu)
        (noContB_sound _ (by decide)) (stepsB_sound _ true _ (by decide))) ?_
    rintro u _ rfl
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hf1

/-! ## 3. `decode_header` (`~1.53T` vs `1.29e20`) -/

private def dhTblState : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (hdrSeedPairs, [], [])
    (nm "rlp_decode_fully") InitECandidate.Solver.Rlp.TwFast16.bRdfOrd)
    (nm "rlp_list_to_slices") PayloadDecoder.FastRlpOrd.lsPOrd)
    (nm "hdr_uint_field") bHdrUint)
    (nm "hdr_bytes_field") bHdrBytes)
    (nm "hdr_raw_field") bHdrRaw)
    (nm "hdr_u256_field") bHdrU256)
    (nm "hdr_word_field") bHdrWord

private theorem dhTbl_sound : StateSound σ guestCtx dhTblState :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound hdrSeed_sound
      InitECandidate.Solver.Rlp.TwFast16.rdf_callee_ord)
      PayloadDecoder.FastRlpOrd.ls_callee_ord)
      hdr_uint_cost) hdr_bytes_cost) hdr_raw_cost) hdr_u256_cost) hdr_word_cost

abbrev bDecodeHeaderFast : Nat :=
  1 + InitECandidate.Solver.Rlp.TwFast16.bRdfOrd +
    (1 + PayloadDecoder.FastRlpOrd.lsPOrd +
      (1 + 2 +
        (1 + bHdrBytes + (1 + bHdrBytes + (1 + bHdrBytes + (1 + bHdrBytes + (1 + bHdrBytes +
          (1 + bHdrBytes + (1 + bHdrBytes + (1 + bHdrU256 + (1 + bHdrWord + (1 + bHdrWord +
            (1 + bHdrWord + (1 + bHdrUint + (1 + bHdrWord + (1 + bHdrRaw + (1 + bHdrBytes +
              (1 + bHdrBytes + (1 + bHdrU256 + (1 + bHdrBytes + (1 + bHdrUint + (1 + bHdrWord +
                (1 + bHdrUint + (1 + bHdrWord + (1 + bHdrBytes + (1 + bHdrBytes +
                  max ((1 + bHdrBytes + 0) + ((1 + bHdrUint + 0) + (1 + bHdrWord + 0))) 0))))))))))))))))))))))))))

theorem decode_header_cost_fast : CalleeCost σ guestCtx (nm "decode_header") bDecodeHeaderFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_decode_header) dhTbl_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 227) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

end InitECandidate.Solver.M6.VhFast
