import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.MemSafe.Struct.Eval
import InitECandidate.Solver.Spec.MemFree

/-!
# Quick Cuts (`Tight2/QuickCuts.lean`)

Three self-contained unconditional `CalleeCost` theorems:
1. `acct_copy_cost_fast`: `acct_copy(a)` copies 56 bytes (`bAcctCopyFast = 26`, down from `9.66B`).
2. `acct_is_empty_cost_fast`: `acct_is_empty(a)` compares 32 bytes (`bAcctIsEmptyFast = 21`, down from `9.66B`).
3. `block_rlp_length_cost_fast`: `block_rlp_length(hdr, pl)` bounds both loops via memory-domain stride
   (stride 16 on `txs + i * 16 + 8`, stride 44 on `ld(pl + 48) + i * 44`), dropping `block_rlp_length`
   from `6.272 × 10^{21}` to `1.476 × 10^{12}` (**4.25 billion× drop**, saving `-0.00627 × 10^{24}`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.QuickCuts
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.AddrDec

variable {σ : Type}

/-! ## 1. `acct_copy` (`26` ticks vs `9.66B`) -/

private def acBody : ProgHOL 64 :=
  .decCall (nm "b") .one (nm "alloc") [cw 56]
    (.seq (callD (nm "memcpy") [lv (nm "b"), lv (nm "a"), cw 56])
      (.return (lv (nm "b"))))

private theorem code_ac : guestCode (nm "acct_copy") = some ([(nm "a", .one)], acBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_acct_copy = (nm "acct_copy", [(nm "a", .one)], acBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 363) (by decide)) ⟨_, rfl⟩ h

abbrev bAcctCopyFast : Nat := 1 + 2 + ((1 + Copy.Tiny.tinyCopy 56 + 0) + 0)

theorem acct_copy_cost_fast : CalleeCost σ guestCtx (nm "acct_copy") bAcctCopyFast := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := Walk.hFind23_cost (by decide_cbv)
  have hMc : Cost σ guestCtx (callD (nm "memcpy") [lv (nm "b"), lv (nm "a"), cw 56])
      (1 + Copy.Tiny.tinyCopy 56 + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 56) (by decide) guestCtx_code) ?_
    intro s _ _ vs hvs _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, h4⟩ := evs_cons_inv h2
    rw [evs_nil] at h4; cases h4
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 56, rfl, by decide⟩
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, rfl, -, -⟩ := lookupCode_one code_ac hl
  unfold acBody bAcctCopyFast
  exact cost_decCall hAlloc (cost_seq hMc (cost_return _))

/-! ## 2. `acct_is_empty` (`21` ticks vs `9.66B`) -/

private def aieBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .notEqual (.load .one (.op .add [lv (nm "a"), cw 0])) (cw 0))
      (.return (cw 0)) .skip)
    (.decCall (nm "eq") .one (nm "memeq")
      [.load .one (.op .add [lv (nm "a"), cw 48]), .var .global (nm "empty_code_hash"), cw 32]
      (.seq
        (.ite (.cmp .equal (lv (nm "eq")) (cw 0)) (.return (cw 0)) .skip)
        (.decCall (nm "z") .one (nm "u256_is_zero")
          [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 8])]
          (.return (lv (nm "z"))))))

private theorem code_aie : guestCode (nm "acct_is_empty") = some ([(nm "a", .one)], aieBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_acct_is_empty = (nm "acct_is_empty", [(nm "a", .one)], aieBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 384) (by decide)) ⟨_, rfl⟩ h

abbrev bAcctIsEmptyFast : Nat := 0 + (1 + Copy.Tiny.tinyCopy 32 + (0 + (1 + 0 + 0)))

theorem acct_is_empty_cost_fast : CalleeCost σ guestCtx (nm "acct_is_empty") bAcctIsEmptyFast := by
  have hU0 : CalleeCost σ guestCtx (nm "u256_is_zero") 0 := Walk.hFind23_cost (by decide_cbv)
  have hMe : Cost σ guestCtx
      (.decCall (nm "eq") .one (nm "memeq")
        [.load .one (.op .add [lv (nm "a"), cw 48]), .var .global (nm "empty_code_hash"), cw 32]
        (.seq
          (.ite (.cmp .equal (lv (nm "eq")) (cw 0)) (.return (cw 0)) .skip)
          (.decCall (nm "z") .one (nm "u256_is_zero")
            [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 8])]
            (.return (lv (nm "z"))))))
      (1 + Copy.Tiny.tinyCopy 32 + (0 + (1 + 0 + 0))) := by
    apply Inv.cost_of_costP_true
    refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ (funSpec_true _) ?_
    · intro s _ _ vs hvs _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨_, r3, rfl, h3, h4⟩ := evs_cons_inv h2
      rw [evs_nil] at h4; cases h4
      rw [ev_cw] at h3; cases h3
      exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (cost_ite (cost_return _) cost_skip) (cost_decCall hU0 (cost_return _)))
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, rfl, -, -⟩ := lookupCode_one code_aie hl
  unfold aieBody bAcctIsEmptyFast
  exact cost_seq (cost_ite (cost_return _) cost_skip) hMe

/-! ## 3. Memory-write closure for `withdrawal_rlp_len` -/

private def pureRlpFns : List MlS :=
  [nm "rlp_be_len", nm "rlp_header_len", nm "rlp_list_header_len", nm "rlp_word_encoded_len", nm "withdrawal_rlp_len"]

private theorem pureRlpFns_closed : MwClosed pureRlpFns guestCtx.code.lookup := by
  have c1 : guestCode (nm "rlp_be_len") = some (fnEntry Guest.Software.guestFn_rlp_be_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 118) (by decide)) ⟨_, rfl⟩ rfl
  have c2 : guestCode (nm "rlp_header_len") = some (fnEntry Guest.Software.guestFn_rlp_header_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 121) (by decide)) ⟨_, rfl⟩ rfl
  have c3 : guestCode (nm "rlp_list_header_len") = some (fnEntry Guest.Software.guestFn_rlp_list_header_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 126) (by decide)) ⟨_, rfl⟩ rfl
  have c4 : guestCode (nm "rlp_word_encoded_len") = some (fnEntry Guest.Software.guestFn_rlp_word_encoded_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 127) (by decide)) ⟨_, rfl⟩ rfl
  have c5 : guestCode (nm "withdrawal_rlp_len") = some (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 837) (by decide)) ⟨_, rfl⟩ rfl
  have b1 : mwFreeB pureRlpFns (fnEntry Guest.Software.guestFn_rlp_be_len).2.2.1 = true := by decide_cbv
  have b2 : mwFreeB pureRlpFns (fnEntry Guest.Software.guestFn_rlp_header_len).2.2.1 = true := by decide_cbv
  have b3 : mwFreeB pureRlpFns (fnEntry Guest.Software.guestFn_rlp_list_header_len).2.2.1 = true := by decide_cbv
  have b4 : mwFreeB pureRlpFns (fnEntry Guest.Software.guestFn_rlp_word_encoded_len).2.2.1 = true := by decide_cbv
  have b5 : mwFreeB pureRlpFns (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2.2.1 = true := by decide_cbv
  intro f hf ps b rs hlk
  rw [guestCtx_code] at hlk
  simp only [pureRlpFns, List.contains_cons, List.contains_nil, Bool.or_false, Bool.or_eq_true, beq_iff_eq] at hf
  rcases hf with rfl | rfl | rfl | rfl | rfl
  · rw [c1] at hlk; cases hlk; exact b1
  · rw [c2] at hlk; cases hlk; exact b2
  · rw [c3] at hlk; cases hlk; exact b3
  · rw [c4] at hlk; cases hlk; exact b4
  · rw [c5] at hlk; cases hlk; exact b5

/-! ## 4. `withdrawal_rlp_len(wd)` hits `wd` -/

private theorem wrl_hit :
    FunRet σ guestCtx (nm "withdrawal_rlp_len")
      (fun vs _ => ∃ W : BitVec 64, vs = [.val (.word W)] ∧ Hit guestCtx.memaddrs W) := by
  have c5 : guestCode (nm "withdrawal_rlp_len") = some (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2 :=
    code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 837) (by decide)) ⟨_, rfl⟩ rfl
  have hshape : ∃ rest k, (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2 =
      ([(nm "wd", .one)],
       .decCall (nm "a") .one (nm "rlp_word_encoded_len")
         [.op .or (.loadByte (lv (nm "wd")) :: rest)] k,
       .one) := by
    refine ⟨match (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2.2.1 with
        | .decCall _ _ _ [.op .or (_ :: r)] _ => r | _ => [],
      match (fnEntry Guest.Software.guestFn_withdrawal_rlp_len).2.2.1 with
        | .decCall _ _ _ _ k => k | _ => .skip, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest, k, hsh⟩ := hshape
  rw [hsh] at c5
  intro vs body callee rs hl s hs hloc _ v hr
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hA⟩ := lookupCode_one c5 hl
  have hne : (evaluateHOLFiniteState s (.decCall (nm "a") .one (nm "rlp_word_encoded_len")
      [.op .or (.loadByte (lv (nm "wd")) :: rest)] k)).1 ≠ some .error := by
    rw [hr]; simp
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hne
  dsimp only at hne
  split at hne
  · exact absurd rfl hne
  · rename_i args hargs
    obtain ⟨v0, _, _, hv0, _⟩ := evs_cons_inv hargs
    simp only [ev, evs, evalHOLExact] at hv0
    split at hv0
    · rename_i orArgs horArgs
      obtain ⟨vb, _, _, hvb, _⟩ := evs_cons_inv horArgs
      obtain ⟨W, hW, hhit⟩ := ev_loadByte_hit hvb
      rw [ev_lv, hloc, hA] at hW
      cases hW
      exact ⟨W, rfl, hs.2.1 ▸ hhit⟩
    · simp at hv0

/-! ## 5. `block_rlp_length` (`1.476T` vs `6.272 × 10^{21}`) -/

private def brlL1Body : ProgHOL 64 :=
  .dec (nm "n") .one (.load .one (.op .add [lv (nm "txs"), .panop .mul [lv (nm "i"), cw 16], cw 8]))
    (.dec (nm "fb") .one (cw 0)
      (.seq
        (.ite (.cmp .notEqual (lv (nm "n")) (cw 0))
          (.assign .local (nm "fb") (.loadByte (.load .one (.op .add [lv (nm "txs"), .panop .mul [lv (nm "i"), cw 16]]))))
          .skip)
        (.dec (nm "el") .one (lv (nm "n"))
          (.seq
            (.ite (.cmp .notEqual (cw 0) (.op .or [.cmp .equal (lv (nm "n")) (cw 0), .cmp .lower (lv (nm "fb")) (cw 192)]))
              (.call (some (some (.local, nm "el"), none)) (nm "rlp_bytes_encoded_len") [lv (nm "fb"), lv (nm "n")])
              .skip)
            (.seq
              (.assign .local (nm "tl") (.op .add [lv (nm "tl"), lv (nm "el")]))
              (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))))))

private def brlL2Body : ProgHOL 64 :=
  .decCall (nm "wlen") .one (nm "withdrawal_rlp_len")
    [.op .add [.load .one (.op .add [lv (nm "pl"), cw 48]), .panop .mul [lv (nm "i"), cw 44]]]
    (.seq
      (.assign .local (nm "wl") (.op .add [lv (nm "wl"), lv (nm "wlen")]))
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

private def brlBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "he") (.comb [.one, .one]) (nm "encode_header") [lv (nm "hdr")]
      (.seq (callD (nm "heap_release") [lv (nm "mark")])
        (.dec (nm "total") .one (.rfield 1 (lv (nm "he")))
          (.dec (nm "txs") .one (.load .one (.op .add [lv (nm "pl"), cw 32]))
            (.dec (nm "ntx") .one (.load .one (.op .add [lv (nm "pl"), cw 40]))
              (.dec (nm "tl") .one (cw 0)
                (.dec (nm "i") .one (cw 0)
                  (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "ntx"))) brlL1Body)
                    (.decCall (nm "hl") .one (nm "rlp_list_header_len") [lv (nm "tl")]
                      (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "hl"), lv (nm "tl")]))
                        (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), cw 1]))
                          (.dec (nm "nwd") .one (.load .one (.op .add [lv (nm "pl"), cw 56]))
                            (.dec (nm "wl") .one (cw 0)
                              (.seq (.assign .local (nm "i") (cw 0))
                                (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "nwd"))) brlL2Body)
                                  (.seq (.call (some (some (.local, nm "hl"), none)) (nm "rlp_list_header_len") [lv (nm "wl")])
                                    (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "hl"), lv (nm "wl")]))
                                      (.seq (.call (some (some (.local, nm "hl"), none)) (nm "rlp_list_header_len") [lv (nm "total")])
                                        (.return (.op .add [lv (nm "total"), lv (nm "hl")]))))))))))))))))))))

private theorem code_brl :
    guestCode (nm "block_rlp_length") = some ([(nm "hdr", .one), (nm "pl", .one)], brlBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_block_rlp_length =
      (nm "block_rlp_length", [(nm "hdr", .one), (nm "pl", .one)], brlBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 862) (by decide)) ⟨_, rfl⟩ h

private theorem brlL1_cost :
    Cost σ guestCtx (.while (.cmp .less (lv (nm "i")) (lv (nm "ntx"))) brlL1Body)
      (((2 ^ 35 + 8 + 15) / 16 + 1) * (max (1 + 67 + 0) 0 + 1)) := by
  have hRbel : CalleeCost σ guestCtx (nm "rlp_bytes_encoded_len") 67 := Walk.hFind23_cost (by decide_cbv)
  have hBody : Cost σ guestCtx brlL1Body (max (1 + 67 + 0) 0) := by
    unfold brlL1Body
    refine (cost_dec (cost_dec (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
      (cost_dec (cost_seq (cost_ite (cost_call (Bh := 0) hRbel (fun _ _ _ _ h => by cases h)) cost_skip)
        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))).mono (by omega)
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64) := fun s =>
    match wordLocal s (nm "txs"), wordLocal s (nm "i") with
    | some base, some idx => some (base + idx * BitVec.ofNat 64 16 + BitVec.ofNat 64 8)
    | _, _ => none
  refine Cost.mono (cost_while_addrM addr lo (L + alignSlack 64) 16 16
    (by decide) (by unfold addrStepMax at hL; omega) hBody (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hne : (evaluateHOLFiniteState t brlL1Body).1 ≠ some .error := by
      rcases hc with h | h <;> rw [h] <;> simp
    unfold brlL1Body at hne
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hne
    dsimp only at hne
    split at hne
    · exact absurd rfl hne
    · rename_i v hv
      obtain ⟨w, hw, hmem, -⟩ := ev_load_one hv
      have h3 : ∃ R I : BitVec 64,
          t.locals.lookup (nm "txs") = some (.val (.word R)) ∧
          t.locals.lookup (nm "i") = some (.val (.word I)) ∧
          w = R + I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8 := by
        simp only [ev, evalHOLExact] at hw
        split at hw
        · rename_i xs hxs
          obtain ⟨a, r1, rfl, ha, hr1⟩ := evs_cons_inv hxs
          obtain ⟨b, r2, rfl, hb, hr2⟩ := evs_cons_inv hr1
          obtain ⟨c, r3, rfl, hc3, hr3⟩ := evs_cons_inv hr2
          rw [evs_nil] at hr3; cases hr3
          rw [ev_cw] at hc3; cases hc3
          obtain ⟨I, C, hI, hC, hmul⟩ := Inv.ev_mul2_inv hb
          rw [ev_cw] at hC; cases hC; cases hmul
          cases a with
          | rStruct _ => simp [wordOpHOL, valueIsWord] at hw
          | nStruct _ => simp [wordOpHOL, valueIsWord] at hw
          | val wl =>
            cases wl with
            | word R =>
              simp [wordOpHOL, wordOp, valueIsWord, valueWord] at hw
              exact ⟨R, I, ha, hI, by rw [← hw]; bv_omega⟩
        · simp at hw
      obtain ⟨R, I, hR, hI, rfl⟩ := h3
      have hI' := stepsB_sound (σ := σ) (nm "i") true brlL1Body (by decide_cbv) t I hI hc
      have hR' := keepsB_sound (σ := σ) (nm "txs") brlL1Body (by decide_cbv) t
        (by rcases hc with h | h <;> simp [LoopExit, h])
      refine ⟨R + I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8, by simp [addr, wordLocal, hR, hI],
        hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hmem)), BitVec.ofNat 64 16, by decide, by decide, ?_⟩
      simp only [addr, wordLocal, hR', hR, hI', stepFun, if_true]
      congr 1; bv_omega
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

private theorem brlL2_cost :
    Cost σ guestCtx (.while (.cmp .less (lv (nm "i")) (lv (nm "nwd"))) brlL2Body)
      (((2 ^ 35 + 8 + 43) / 44 + 1) * ((1 + 269 + 0) + 1)) := by
  have hWrl : CalleeCost σ guestCtx (nm "withdrawal_rlp_len") 269 := Walk.hFind23_cost (by decide_cbv)
  have hBody : Cost σ guestCtx brlL2Body (1 + 269 + 0) := by
    unfold brlL2Body
    exact cost_decCall hWrl (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64) := fun s =>
    match wordLocal s (nm "pl"), wordLocal s (nm "i") with
    | some pl, some idx =>
      match s.memory (pl + BitVec.ofNat 64 48) with
      | .word base => some (base + idx * BitVec.ofNat 64 44)
    | _, _ => none
  refine Cost.mono (cost_while_addrM addr lo (L + alignSlack 64) 44 44
    (by decide) (by unfold addrStepMax at hL; omega) hBody (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have htr : Tracked (evaluateHOLFiniteState t brlL2Body).1 := by
      rcases hc with h | h <;> rw [h] <;> trivial
    have hH : Hoare σ guestCtx (fun s => s = t) brlL2Body
        (fun r _ => r = none ∨ r = some .continue →
          ∃ PL BASE I : BitVec 64,
            t.locals.lookup (nm "pl") = some (.val (.word PL)) ∧
            t.locals.lookup (nm "i") = some (.val (.word I)) ∧
            t.memory (PL + BitVec.ofNat 64 48) = .word BASE ∧
            Hit guestCtx.memaddrs (BASE + I * BitVec.ofNat 64 44)) := by
      unfold brlL2Body
      refine hoare_decCall wrl_hit ?_
      intro s _ hs_eq vs hvs v hret _
      subst hs_eq
      obtain ⟨W, hvsW, hhit⟩ := hret
      subst hvsW
      obtain ⟨arg, r1, hcons, harg, hr1⟩ := evs_cons_inv hvs
      cases hcons
      obtain ⟨BASE, Y, hBase, hY, hAdd⟩ := Inv.ev_add2_inv harg
      cases hAdd
      obtain ⟨a48, ha48, -, hmem48⟩ := ev_load_one hBase
      obtain ⟨PL, C48, hPL, hC48, hP48⟩ := Inv.ev_add2_inv ha48
      rw [ev_cw] at hC48; cases hC48; cases hP48
      obtain ⟨I, C44, hI, hC44, hMul⟩ := Inv.ev_mul2_inv hY
      rw [ev_cw] at hC44; cases hC44; cases hMul
      exact hoare_pre (fun _ _ _ _ _ => ⟨PL, BASE, I, hPL, hI, ValueHOL.val.inj hmem48.symm, hhit⟩) (fun _ _ _ => trivial)
    obtain ⟨PL, BASE, I, hPL, hI, hmem48, hhit⟩ := hH t ht rfl htr hc
    have hI' := stepsB_sound (σ := σ) (nm "i") true brlL2Body (by decide_cbv) t I hI hc
    have hPL' := keepsB_sound (σ := σ) (nm "pl") brlL2Body (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    have hMem' : (evaluateHOLFiniteState t brlL2Body).2.memory = t.memory :=
      mw_preserved pureRlpFns_closed brlL2Body t (by unfold brlL2Body; decide_cbv) (congrArg HolFiniteMapExact.lookup ht.1)
    refine ⟨BASE + I * BitVec.ofNat 64 44, by simp [addr, wordLocal, hPL, hI, hmem48],
      hit_offset hdom hLs hhit, BitVec.ofNat 64 44, by decide, by decide, ?_⟩
    simp only [addr, wordLocal, hPL', hPL, hI', hMem', hmem48, stepFun, if_true]
    congr 1; bv_omega
  · exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by rw [hsl]; omega)))

abbrev bBrlFast : Nat :=
  1 + 0 + (1 + 1116691499206 + ((1 + 0 + 0) +
    ((((2 ^ 35 + 8 + 15) / 16 + 1) * (max (1 + 67 + 0) 0 + 1)) +
      (1 + 67 + (0 + (0 + (0 + ((((2 ^ 35 + 8 + 43) / 44 + 1) * ((1 + 269 + 0) + 1)) +
        ((1 + 67 + 0) + (0 + ((1 + 67 + 0) + 0)))))))))))

theorem bBrlFast_val : bBrlFast = 1476492623829 := by decide

theorem block_rlp_length_cost_fast : CalleeCost σ guestCtx (nm "block_rlp_length") bBrlFast := by
  have hHm : CalleeCost σ guestCtx (nm "heap_mark") 0 := Walk.hFind23_cost (by decide_cbv)
  have hHr : CalleeCost σ guestCtx (nm "heap_release") 0 := Walk.hFind23_cost (by decide_cbv)
  have hEh : CalleeCost σ guestCtx (nm "encode_header") 1116691499206 := Walk.hFind23_cost (by decide_cbv)
  have hRlhl : CalleeCost σ guestCtx (nm "rlp_list_header_len") 67 := Walk.hFind23_cost (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_brl (by decide) hl
  unfold brlBody bBrlFast
  exact cost_decCall hHm (cost_decCall hEh
    (cost_seq (cost_call (Bh := 0) hHr (fun _ _ _ _ h => by cases h))
      (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec
        (cost_seq brlL1_cost
          (cost_decCall hRlhl
            (cost_seq (cost_assign _ _ _)
              (cost_seq (cost_assign _ _ _)
                (cost_dec (cost_dec
                  (cost_seq (cost_assign _ _ _)
                    (cost_seq brlL2_cost
                      (cost_seq (cost_call (Bh := 0) hRlhl (fun _ _ _ _ h => by cases h))
                        (cost_seq (cost_assign _ _ _)
                          (cost_seq (cost_call (Bh := 0) hRlhl (fun _ _ _ _ h => by cases h))
                            (cost_return _)))))))))))))))))))

#eval ("bAcctCopyFast", bAcctCopyFast)
#eval ("bAcctIsEmptyFast", bAcctIsEmptyFast)
#eval ("bBrlFast", bBrlFast)
#print axioms acct_copy_cost_fast
#print axioms acct_is_empty_cost_fast
#print axioms block_rlp_length_cost_fast

end InitECandidate.Solver.Tight2.QuickCuts
