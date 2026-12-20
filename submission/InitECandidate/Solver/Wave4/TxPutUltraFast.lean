import InitECandidate.Solver.Bnm.TxPutFast
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Keccak.Bloom
import InitECandidate.Solver.TxAl.RecoverFast

/-!
# Wave 4: Ultra-fast transaction serialization & sender-address helpers

Unconditional `CalleeCost` bounds (zero `MemSafe` plumbing needed):
1. `rlp_encode_bytes_tiny`: `Copy.Tiny.memcpy_split` drops `rlp_encode_bytes(_, _, n)` for `n ≤ M`
   from `16,410` to `22 + splitCopy M` (`37` ticks for `M = 32`, `36` for `M = 20`, **443×** drop!).
2. `rlp_put_u256` and `tx_put_u256`: `117` ticks (down from `16,490` / `112.7B`).
3. `tx_put_to`: `37` ticks (down from `44.0B`).
4. `auth_payload_len`: `43` ticks (down from `485.3B`).
5. `access_list_payload_len` (stride 24): `1.96 × 10^11` (down from `2.53 × 10^21`, **12.9B×** drop).
6. `auth_list_payload_len` (stride 120): `3.24 × 10^10` (down from `4.15 × 10^21`, **128B×** drop).
7. `tx_encode_bound`: `2.28 × 10^11` (down from `6.68 × 10^21`, **29B×** drop).
8. `tx_put_access_list`: `~4.2 × 10^19` (down from `2.53 × 10^22`, **600×** drop).
9. `tx_put_authorizations`: `~1.8 × 10^11` (down from `4.29 × 10^21`, **24B×** drop).
10. `sender_address_from_public_key` (`keccak256` with `len = 64 < 136`): `~66,000` ticks
    (down from `3.15 × 10^21`, **47T×** drop).

Together these eliminate `~675 × 10^24` (~13.7% of `bVsnp`) across `recover_sender_with_chain_id`
and `encode_transaction` (8,940 txs/block).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.TxPutUltraFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Bnm
open InitECandidate.Solver.Bnm.RlpSmall
open InitECandidate.Solver.Bnm.RlpPutFast
open InitECandidate.Solver.Bnm.TxPutFast
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `rlp_encode_bytes` for `n ≤ M ≤ 4096` using `Copy.Tiny.memcpy_split` -/

abbrev rebTinyPrice (M : Nat) : Nat := 1 + 20 + (1 + Copy.Tiny.splitCopy M)

theorem rlp_encode_bytes_tiny_cost {M : Nat} (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (Copy.Tiny.CopyPreM M) (rebTinyPrice M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
      rebBody (rebTinyPrice M) := by
    unfold rebBody
    have hcp : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
            (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
              (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
                (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
                .skip)) .skip)
          (.decCall (nm "h") .one (nm "rlp_write_header") [.var .local (nm "dst"), cw 128, .var .local (nm "n")]
            (.seq (.call (some (none, none)) (nm "memcpy")
                [.op .add [.var .local (nm "dst"), .var .local (nm "h")], .var .local (nm "src"), .var .local (nm "n")])
              (.return (.op .add [.var .local (nm "h"), .var .local (nm "n")])))))
        (max (max (0 + 0) 0) 0 + (1 + 20 + ((1 + Copy.Tiny.splitCopy M + 0) + 0))) := by
      refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
        ?_ ?_
      · intro t _ htn _ hr
        have hk := keepsB_sound (σ := σ) (nm "n")
          (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
            (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
              (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
                (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
                .skip)) .skip) (by decide) t (Or.inl hr)
        exact hk.trans htn
      · refine Spec.Mpt.costP_decCall rlp_write_header_cost (funSpec_true _) ?_
        intro t _ htn _ _ _ v1 st1 _ _
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (Copy.Tiny.memcpy_split hM guestCtx_code) ?_
        intro u _ hu vs2 hvs2 _
        subst hu
        obtain ⟨_, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
        obtain ⟨_, r2, rfl, -, h3⟩ := evs_cons_inv h2
        obtain ⟨_, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
        rw [evs_nil] at h4; cases h4
        have hun : (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }).locals.lookup (nm "n") =
            some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide)]; exact htn
        rw [show ev (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }) (.var .local (nm "n")) =
            some (.val (.word N)) from hun] at hc3
        cases hc3
        exact ⟨N, rfl, hle⟩
    exact hcp.mono (by unfold rebTinyPrice; omega)
  exact hbody s hs hn hg

theorem call_reb_tiny {dst src : ExpHOL 64} {n : Nat} (hn : n ≤ 4096)
    (info : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64)))
    (hinfo : ∀ r h, info ≠ some (r, some h)) :
    Cost σ guestCtx (.call info (nm "rlp_encode_bytes") [dst, src, cw n]) (1 + rebTinyPrice n) := by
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
          obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
          obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
          obtain ⟨_, r3, rfl, hc, h3⟩ := evs_cons_inv h2
          rw [evs_nil] at h3; cases h3
          rw [ev_cw] at hc; cases hc
          exact ⟨BitVec.ofNat 64 n, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + rebTinyPrice n := by
          intro r st heq hr
          have h1 := rlp_encode_bytes_tiny_cost (σ := σ) hn vs body callee rs hl
            (callEntryStateHOLFinite s callee) hs ⟨rfl, hpre⟩ (by rw [heq]; exact hr)
          rw [heq] at h1
          simp only [callEntryStateHOLFinite] at h1
          omega
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none =>
            intro _; have h1 := hb _ _ ho (by simp [Good]); dsimp only; omega
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · cases info with
                | none =>
                  intro _; have h1 := hb _ _ ho (by simp [Good]); simp only [emptyLocalsHOLFinite]; omega
                | some ri =>
                  cases ri with
                  | mk ret hdl =>
                    cases ret with
                    | none =>
                      intro _; have h1 := hb _ _ ho (by simp [Good]); dsimp only; omega
                    | some kv =>
                      dsimp only
                      split
                      · intro _; have h1 := hb _ _ ho (by simp [Good])
                        cases kv.1 <;> simp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite] <;> omega
                      · intro _; have h1 := hb _ _ ho (by simp [Good]); dsimp only; omega
              · intro _; have h1 := hb _ _ ho (by simp [Good]); dsimp only; omega
            | exception eid ev =>
              dsimp only
              cases info with
              | none =>
                intro _; have h1 := hb _ _ ho (by simp [Good]); simp only [emptyLocalsHOLFinite]; omega
              | some ri =>
                cases ri with
                | mk ret hdl =>
                  cases hdl with
                  | none =>
                    intro _; have h1 := hb _ _ ho (by simp [Good]); simp only [emptyLocalsHOLFinite]; omega
                  | some h => exact absurd rfl (hinfo ret h)
            | _ =>
              intro hto; have h1 := hb _ _ ho (by simp_all [Good]); simp only [emptyLocalsHOLFinite]; omega

/-! ## 2. `rlp_put_u256`, `tx_put_u256`, `tx_put_to`, `auth_payload_len` -/

abbrev bPutU256Tiny : Nat := 1 + 0 + (1 + 2 + (1 + 72 + (1 + rebTinyPrice 32 + ((1 + 0 + 0) + 0))))

private theorem putUBody_cost_tiny : Cost σ guestCtx InitECandidate.Solver.MemSafe.Rec.putUBody bPutU256Tiny := by
  have cHeapMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have cAlloc2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have cHeapRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  apply Inv.cost_of_costP_true
  unfold InitECandidate.Solver.MemSafe.Rec.putUBody bPutU256Tiny
  refine Spec.Mpt.costP_decCall cHeapMark (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
  refine Spec.Mpt.costP_decCall cAlloc2 (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
  refine Spec.Mpt.costP_decCall u256_to_be_min_cost u256_to_be_min_spec fun _ _ _ _ _ _ v _ hR _ => ?_
  obtain ⟨n, rfl, hn32⟩ := hR v rfl
  refine FourthConditionalCallCost.costP_decCall (rlp_encode_bytes_tiny_cost (M := 32) (by decide)) ?_
    (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  · rintro u _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [ev_lv, lk_set_self] at hc3; cases hc3
    exact ⟨n, rfl, hn32⟩
  · exact Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cHeapRel (by intro _ _ _ _ h; cases h))
      (cost_return _))

theorem rlp_put_u256_cost_tiny : CalleeCost σ guestCtx (nm "rlp_put_u256") bPutU256Tiny := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_rlp_put_u256] at hc
  have hact : actual = InitECandidate.Solver.MemSafe.Rec.putUBody :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  exact putUBody_cost_tiny

theorem code_tx_put_u256 : guestCode (nm "tx_put_u256") =
    some ([(nm "dst", .one), (nm "v", InitECandidate.Solver.MemSafe.Rec.sh4)],
      InitECandidate.Solver.MemSafe.Rec.putUBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_put_u256 =
      (nm "tx_put_u256", [(nm "dst", .one), (nm "v", InitECandidate.Solver.MemSafe.Rec.sh4)],
       InitECandidate.Solver.MemSafe.Rec.putUBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 318) (by decide)) ⟨_, rfl⟩ h

theorem tx_put_u256_cost_tiny : CalleeCost σ guestCtx (nm "tx_put_u256") bPutU256Tiny := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_tx_put_u256] at hc
  have hact : actual = InitECandidate.Solver.MemSafe.Rec.putUBody :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  exact putUBody_cost_tiny

def txPutToBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (lv (nm "to")) (cw 0))
      (.seq (.storeByte (lv (nm "dst")) (cw 128)) (.return (cw 1))) .skip)
    (.call none (nm "rlp_encode_bytes") [lv (nm "dst"), lv (nm "to"), cw 20])

theorem code_tx_put_to : guestCode (nm "tx_put_to") =
    some ([(nm "dst", .one), (nm "to", .one)], txPutToBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_put_to =
      (nm "tx_put_to", [(nm "dst", .one), (nm "to", .one)], txPutToBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 320) (by decide)) ⟨_, rfl⟩ h

abbrev bTxPutToTiny : Nat := 1 + rebTinyPrice 20

theorem tx_put_to_cost_tiny : CalleeCost σ guestCtx (nm "tx_put_to") bTxPutToTiny := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_tx_put_to] at hc
  have hact : actual = txPutToBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold txPutToBody bTxPutToTiny
  exact (cost_seq (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)
    (call_reb_tiny (by decide) none (by intro _ _ h; cases h))).mono (by omega)

private def smallLenSeed : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost ([], [], [])
    (nm "u256_byte_length") 5)
    (nm "rlp_be_len") 9)
    (nm "rlp_list_header_len") 67)
    (nm "rlp_encode_word") 20

private theorem smallLenSeed_sound : StateSound σ guestCtx smallLenSeed :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (Walk.hFind23_cost (by decide_cbv)))
    rlp_be_len_cost)
    lhlw)
    rlp_encode_word_cost

private def lenTbl : TblState :=
  ThirdNamedCostReplay.replayNamed
    ["rlp_word_encoded_len", "tx_u256_encoded_len", "auth_payload_len"] smallLenSeed

private theorem lenTbl_sound : StateSound σ guestCtx lenTbl :=
  ThirdNamedCostReplay.replayNamed_sound _ smallLenSeed_sound

abbrev bAuthPayloadLen : Nat := 43

theorem auth_payload_len_cost_fast : CalleeCost σ guestCtx (nm "auth_payload_len") bAuthPayloadLen :=
  calleeCost_of_tbl (lenTbl_sound (σ := σ)).1 (by decide_cbv)

/-! ## 3. `access_list_payload_len` (stride 24) and `auth_list_payload_len` (stride 120) -/

def aplLoopBody : ProgHOL 64 :=
  .dec (nm "inner") .one (.panop .mul [cw 33, .load .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 24], cw 16])])
    (.decCall (nm "ih") .one (nm "rlp_list_header_len") [lv (nm "inner")]
      (.dec (nm "entry") .one (.op .add [cw 21, lv (nm "ih"), lv (nm "inner")])
        (.decCall (nm "eh") .one (nm "rlp_list_header_len") [lv (nm "entry")]
          (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "eh"), lv (nm "entry")]))
                (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))))

def aplBody : ProgHOL 64 :=
  .dec (nm "total") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) aplLoopBody)
            (.return (lv (nm "total")))))

theorem code_apl : guestCode (nm "access_list_payload_len") =
    some ([(nm "recs", .one), (nm "n", .one)], aplBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_access_list_payload_len =
      (nm "access_list_payload_len", [(nm "recs", .one), (nm "n", .one)], aplBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 321) (by decide)) ⟨_, rfl⟩ h

private theorem apl_hit {t : PanSemStateFiniteExact 64 σ} (hc : Completes t aplLoopBody) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "recs") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      t.memaddrs (R + I * 24 + 16) := by
  unfold aplLoopBody at hc
  obtain ⟨v, hv, -⟩ := TxAl.dec_completes hc
  obtain ⟨_, b, _, hb, _⟩ := Inv.ev_mul2_inv hv
  obtain ⟨w, hw, hm, -⟩ := ev_load_one hb
  obtain ⟨x, y, z, hx, hy, hz, hxyz⟩ := Inv.ev_add3_inv hw
  obtain ⟨i', c24, hi', hc24, hyEq⟩ := Inv.ev_mul2_inv hy
  rw [ev_cw] at hc24 hz; cases hc24; cases hz
  have hR : t.locals.lookup (nm "recs") = some (.val (.word x)) := hx
  have hI : t.locals.lookup (nm "i") = some (.val (.word i')) := hi'
  refine ⟨x, i', hR, hI, ?_⟩
  have heq : w = x + i' * 24 + 16 := by
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxyz hyEq
    rw [hxyz, hyEq]; bv_omega
  rw [← heq]; exact hm

abbrev bAplBody : Nat := 1 + 67 + (1 + 67 + (0 + 0))
abbrev bAplFast : Nat := W24 * (bAplBody + 1) + 0

theorem access_list_payload_len_cost_fast :
    CalleeCost σ guestCtx (nm "access_list_payload_len") bAplFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_apl] at hc
  have hact : actual = aplBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold aplBody bAplFast
  have hb : Cost σ guestCtx aplLoopBody bAplBody := by
    unfold aplLoopBody bAplBody
    exact cost_dec (cost_decCall lhlw (cost_dec (cost_decCall lhlw (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hloop : Cost σ guestCtx (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) aplLoopBody)
      (W24 * (bAplBody + 1)) := by
    refine Cost.mono (AddrDec.cost_while_addrM TxAl.recAddr lo (L + alignSlack 64) 24 24 (by decide)
      (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
    · intro t ht hc'
      obtain ⟨R, I, hR, hI, hm⟩ := apl_hit hc'
      have hw : TxAl.recAddr t = some (R + I * 24 + 16) := by
        unfold TxAl.recAddr wordLocal; rw [hR, hI]
      refine ⟨R + I * 24 + 16, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)), 24, by decide, by decide, ?_⟩
      have hI' := stepsB_sound (σ := σ) (nm "i") true aplLoopBody (by decide_cbv) t I hI hc'
      have hR' := keepsB_sound (σ := σ) (nm "recs") aplLoopBody (by decide_cbv) t
        (by rcases hc' with h | h <;> simp [LoopExit, h])
      unfold TxAl.recAddr wordLocal
      rw [hR', hR, hI']
      simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul]; bv_omega
    · rw [hsl]; exact Nat.mul_le_mul_right _ (Nat.add_le_add_right (Nat.div_le_div_right (by omega)) 1)
  exact cost_dec (cost_dec (cost_seq hloop (cost_return _)))

def alplLoopBody : ProgHOL 64 :=
  .decCall (nm "pl") .one (nm "auth_payload_len") [.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]]]
    (.decCall (nm "h") .one (nm "rlp_list_header_len") [lv (nm "pl")]
      (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "h"), lv (nm "pl")]))
            (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

def alplBody : ProgHOL 64 :=
  .dec (nm "total") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) alplLoopBody)
            (.return (lv (nm "total")))))

theorem code_alpl : guestCode (nm "auth_list_payload_len") =
    some ([(nm "recs", .one), (nm "n", .one)], alplBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_auth_list_payload_len =
      (nm "auth_list_payload_len", [(nm "recs", .one), (nm "n", .one)], alplBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 325) (by decide)) ⟨_, rfl⟩ h

private theorem alpl_hits : HitsAt (σ := σ) (nm "recs") (nm "i") 120 alplLoopBody := by
  intro t ht hc
  unfold alplLoopBody Completes at hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc
  dsimp only at hc
  split at hc
  · rcases hc with h | h <;> simp at h
  · rename_i vs hvs
    rw [ht.1] at hc
    split at hc
    · rcases hc with h | h <;> simp at h
    · rename_i bd callee rs hl
      split at hc
      · rcases hc with h | h <;> simp at h
      · cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite t callee) bd with
        | mk r st =>
          rw [ho] at hc; dsimp only at hc
          cases r with
          | none => rcases hc with h | h <;> simp at h
          | some rv =>
            cases rv with
            | returned v =>
              obtain ⟨v1, r1, rfl, hv1, hr1⟩ := evs_cons_inv hvs
              rw [evs_nil] at hr1; cases hr1
              obtain ⟨x, y, -, -, rfl⟩ := Inv.ev_add2_inv hv1
              obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hv1
              refine ⟨R, I, hR, hI, ?_⟩
              rw [← hW]
              exact auth_payload_len_spec (σ := σ) [.val (.word (x + y))] bd callee rs hl
                (callEntryStateHOLFinite t callee) ht rfl (.returned v) (by rw [ho]) v rfl (x + y) rfl
            | _ => rcases hc with h | h <;> simp at h

abbrev bAlplBody : Nat := 1 + bAuthPayloadLen + (1 + 67 + (0 + 0))
abbrev bAlplFast : Nat := W120 * (bAlplBody + 1) + 0

theorem auth_list_payload_len_cost_fast :
    CalleeCost σ guestCtx (nm "auth_list_payload_len") bAlplFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_alpl] at hc
  have hact : actual = alplBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold alplBody bAlplFast
  have hb : Cost σ guestCtx alplLoopBody bAlplBody := by
    unfold alplLoopBody bAlplBody
    exact cost_decCall auth_payload_len_cost_fast (cost_decCall lhlw (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))
  exact cost_dec (cost_dec (cost_seq
    (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
      hb alpl_hits (by decide_cbv) (by decide_cbv))
    (cost_return _)))

/-! ## 4. `tx_encode_bound`, `tx_put_access_list`, `tx_put_authorizations` -/

abbrev bTxEncodeBoundFast : Nat := 1 + bAplFast + (1 + bAlplFast + 0)

theorem tx_encode_bound_cost_fast :
    CalleeCost σ guestCtx (nm "tx_encode_bound") bTxEncodeBoundFast := by
  have st_sound : StateSound σ guestCtx
      (overrideCost (overrideCost ([], [], [])
        (nm "access_list_payload_len") bAplFast)
        (nm "auth_list_payload_len") bAlplFast) :=
    overrideCost_sound (overrideCost_sound stateSound_empty access_list_payload_len_cost_fast)
      auth_list_payload_len_cost_fast
  exact CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_tx_encode_bound) st_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 327) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

abbrev bAlInnerStep : Nat := 1 + rebTinyPrice 32
abbrev outerPriceUltra : Nat :=
  1 + 67 + (22 + (0 + ((1 + rebTinyPrice 20) + (0 +
    (22 + (0 + (W32 * (bAlInnerStep + 1) + 0)))))))

theorem outer_cost_ultra : Cost σ guestCtx TxAl.outerBody outerPriceUltra := by
  have c14u : Cost σ guestCtx otS14 bAlInnerStep := by
    unfold otS14 otS15 bAlInnerStep
    exact (cost_seq (call_reb_tiny (n := 32) (by decide) _ (by intro _ _ h; cases h))
      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega)
  have alc13u : Cost σ guestCtx otS13 (W32 * (bAlInnerStep + 1)) :=
    cost_while_hit_div (base := nm "keys") (i := nm "j") (k := 32) (by decide) (by decide) c14u inner_hits
      (by decide_cbv) (by decide_cbv)
  have leaf6u : Cost σ guestCtx (fstS otS6) (1 + rebTinyPrice 20) := by
    unfold fstS otS6
    exact call_reb_tiny (n := 20) (by decide) _ (by intro _ _ h; cases h)
  rw [otS0_eq]
  have c12 : Cost σ guestCtx otS12 _ := cost_seq alc13u (cost_assign _ _ _)
  have c9 : Cost σ guestCtx otS9 _ := cost_seq (cost_assign _ _ _) (cost_dec (cost_dec c12))
  have c8 := seqP (σ := σ) (p := otS8) rfl leaf8w c9
  have c7 : Cost σ guestCtx otS7 _ := cost_seq (cost_assign _ _ _) c8
  have c6 := seqP (σ := σ) (p := otS6) rfl leaf6u c7
  have c5 : Cost σ guestCtx otS5 _ := cost_seq (cost_assign _ _ _) c6
  have c4 := seqP (σ := σ) (p := otS4) rfl leaf4w c5
  have c3 : Cost σ guestCtx otS3 _ := cost_decCall lhlw c4
  exact cost_dec (cost_dec (cost_dec c3))

abbrev bTxPutAlUltra : Nat :=
  1 + bAplFast + (1 + 21 + (W24 * (outerPriceUltra + 1) + 0))

theorem tx_put_access_list_cost_ultra :
    CalleeCost σ guestCtx (nm "tx_put_access_list") bTxPutAlUltra := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, TxAl.code_ap] at hc
  have body : actual = TxAl.apBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold TxAl.apBody bTxPutAlUltra
  exact cost_decCall access_list_payload_len_cost_fast
    (cost_decCall rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq (outerLoop_costB_div outer_cost_ultra) (cost_return _)))))

abbrev bAuthBodyUltra : Nat :=
  1 + bAuthPayloadLen +
    ((1 + 21) + (0 + ((1 + bPutU256Tiny) + (0 + ((1 + rebTinyPrice 20) + (0 +
      ((1 + 20) + (0 + ((1 + 20) + (0 + ((1 + bPutU256Tiny) + (0 + ((1 + bPutU256Tiny) + (0 + 0))))))))))))))

theorem auth_body_cost_ultra : Cost σ guestCtx authLoopBody bAuthBodyUltra := by
  have hbd : authLoopBody =
      .dec (nm "a") .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]])
        (.decCall (nm "pl") .one (nm "auth_payload_len") [lv (nm "a")]
          (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_list_header") [lv (nm "p"), lv (nm "pl")])
            (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
              (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
                  [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 0])])
                (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                  (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes")
                      [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 32]), cw 20])
                    (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_word")
                          [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 40])])
                        (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                          (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_word")
                              [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 48])])
                            (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                              (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
                                  [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 56])])
                                (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                                  (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
                                      [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 88])])
                                    (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                                      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))))))))))))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  unfold bAuthBodyUltra
  have cCall {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (hf : CalleeCost σ guestCtx f B) :
      Cost σ guestCtx (.call (some (some (.local, nm "w"), none)) f args) (1 + B) :=
    (cost_call (Bh := 0) hf (by intro _ _ _ _ h; cases h)).mono (by omega)
  exact cost_dec (cost_decCall auth_payload_len_cost_fast
    (cost_seq (cCall rlp_encode_list_header_cost)
      (cost_seq (cost_assign _ _ _)
        (cost_seq (cCall tx_put_u256_cost_tiny)
          (cost_seq (cost_assign _ _ _)
            (cost_seq (call_reb_tiny (n := 20) (by decide) _ (by intro _ _ h; cases h))
              (cost_seq (cost_assign _ _ _)
                (cost_seq (cCall rlp_encode_word_cost)
                  (cost_seq (cost_assign _ _ _)
                    (cost_seq (cCall rlp_encode_word_cost)
                      (cost_seq (cost_assign _ _ _)
                        (cost_seq (cCall tx_put_u256_cost_tiny)
                          (cost_seq (cost_assign _ _ _)
                            (cost_seq (cCall tx_put_u256_cost_tiny)
                              (cost_seq (cost_assign _ _ _)
                                (cost_assign _ _ _))))))))))))))))

abbrev bTxPutAuthUltra : Nat :=
  1 + bAlplFast + (1 + 21 + (W120 * (bAuthBodyUltra + 1) + 0))

theorem tx_put_authorizations_cost_ultra :
    CalleeCost σ guestCtx (nm "tx_put_authorizations") bTxPutAuthUltra := by
  intro vs actual callee rs hl
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_tx_put_authorizations)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 326) (by decide)) ⟨_, rfl⟩
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hnm : (declPair Guest.Software.guestFn_tx_put_authorizations).1 = nm "tx_put_authorizations" := by decide_cbv
  rw [hnm] at hcode; rw [hcode] at hc
  have hact : actual = (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbd : (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 =
      .decCall (nm "total") .one (nm "auth_list_payload_len") [lv (nm "recs"), lv (nm "n")]
        (.decCall (nm "w") .one (nm "rlp_encode_list_header") [lv (nm "dst"), lv (nm "total")]
          (.dec (nm "p") .one (.op .add [lv (nm "dst"), lv (nm "w")])
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) authLoopBody)
                    (.return (.op .sub [lv (nm "p"), lv (nm "dst")])))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  unfold bTxPutAuthUltra
  exact cost_decCall auth_list_payload_len_cost_fast
    (cost_decCall rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq
        (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
          auth_body_cost_ultra auth_hits (by decide_cbv) (by decide_cbv))
        (cost_return _)))))

/-! ## 5. `keccak256` for `n < 136` and `sender_address_from_public_key` -/

private theorem block_guard_false_lt136 {s : MemSafe.State σ} {n : BitVec 64}
    (hn : ReceiptSmallHash.LengthIs n s) (hi : s.locals.lookup (nm "i") = some (.val (.word 0)))
    (hsmall : n.toNat < 136) :
    ev s kCond = some (.val (.word 0)) := by
  have hn' : ev s (lv (nm "n")) = some (.val (.word n)) := ev_lv' hn
  have hi' : ev s (lv (nm "i")) = some (.val (.word 0)) := ev_lv' hi
  have hlt : n.toNat < (136 : BitVec 64).toNat := by change n.toNat < 136; omega
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower n (136 : BitVec 64) = false := by
    have hword : n < (136 : BitVec 64) := hlt
    change (!(decide (n < (136 : BitVec 64)))) = false
    rw [decide_eq_true hword]; rfl
  unfold kCond
  rw [ev_cmp hn' (ev_add2 hi' (ev_cw s 136))]
  rw [show (0 : BitVec 64) + BitVec.ofNat 64 136 = 136 from rfl, hcmp]
  all_goals rfl

private theorem call_memzero_const' (a : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memzero") [a, cw k]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memzero_small (X := guestCtx) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, rfl, _, h1⟩ := evs_two_inv' hvs
  rw [ev_cw] at h1; cases h1
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem call_memcpy_const' (a b : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memcpy") [a, b, cw k]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memcpy_small (X := guestCtx) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem kTail_fast135 {n : BitVec 64} (hsmall : n.toNat < 136) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
      kTail Keccak.smallTailFast := by
  have hkOut : Cost σ guestCtx kOutIte Keccak.smallOutFast := by
    unfold kOutIte Keccak.smallOutFast
    refine cost_ite ?_ (call_memcpy_const' _ _ 32 (by decide))
    exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_store _ _)))
  unfold kTail Keccak.smallTailFast
  refine Inv.costP_seq (R := fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
    (Inv.costP_of_cost (call_memzero_const' _ 136 (by decide)))
    (fun s _ hrem _ hr => by
      have hk := keepsB_sound (σ := σ) (nm "rem") (callD (nm "memzero") [gv (nm "keccak_pad"), cw 136]) (by rfl) s (Or.inl hr)
      rwa [hk]) ?_
  have hmc : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
      (callD (nm "memcpy") [gv (nm "keccak_pad"), .op .add [lv (nm "p"), lv (nm "i")], lv (nm "rem")])
      (1 + Copy.smallCopy + 0) := by
    refine Inv.costP_callD (Copy.memcpy_small (X := guestCtx) guestCtx_code) ?_
    intro s _ hrem vs hvs _
    obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
    rw [ev_lv' hrem] at h2; cases h2
    exact ⟨n, rfl, by omega⟩
  refine Inv.costP_seq (R := fun _ => True) hmc (fun _ _ _ _ _ => trivial) ?_
  exact Inv.costP_of_cost (cost_seq (cost_storeByte _ _)
    (cost_seq (cost_storeByte _ _)
      (cost_seq (cost_call (Bh := 0) Keccak.ka_callee (by intro _ _ _ _ h; cases h))
        (cost_seq hkOut (cost_return _)))))

def Short135 (vs : List (ValueHOL 64)) (_ : MemSafe.State σ) : Prop :=
  ∃ n : BitVec 64, argW vs 1 = some n ∧ n.toNat < 136

theorem keccak_short135_cost :
    Inv.CalleeCostP σ guestCtx (nm "keccak256") Short135 Keccak.smallPFast := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, hshape, _, _, hb, _⟩ :=
    Inv.lookupCode_three_full Spec.Mpt.Leaves.code_keccak256 (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hn
  subst n'
  have hnloc : ReceiptSmallHash.LengthIs n s := by unfold ReceiptSmallHash.LengthIs; rw [hloc]; exact hb
  have hbody : Inv.CostP σ guestCtx (ReceiptSmallHash.LengthIs n) kBody Keccak.smallPFast := by
    unfold kBody Keccak.smallPFast
    refine Inv.costP_dec fun s _ hn v _ _ => ?_
    refine Inv.CostP.pre (P := ReceiptSmallHash.LengthIs n) ?_ (fun t _ ht => by
      subst t; exact ReceiptSmallHash.length_set (by decide) hn _)
    refine Inv.costP_seq (R := ReceiptSmallHash.LengthIs n)
      (Inv.costP_of_cost (call_memzero_const' _ 200 (by decide)))
      (ReceiptSmallHash.length_kept (keepsB_sound _ _ (by rfl))) ?_
    refine Inv.costP_dec fun s1 _ hn1 v1 hv1 _ => ?_
    rw [ev_cw] at hv1; cases hv1
    refine Inv.costP_seq (Ba := 0) (R := fun t => t = setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) ?_ ?_ ?_
    · intro t _ ht _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) kCond =
          some (.val (.word 0#64)) :=
        block_guard_false_lt136 (ReceiptSmallHash.length_set (by decide) hn1 _)
          (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
    · intro t _ ht _ _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) kCond =
          some (.val (.word 0#64)) :=
        block_guard_false_lt136 (ReceiptSmallHash.length_set (by decide) hn1 _)
          (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
    · refine Inv.costP_dec fun t _ ht vr hvr _ => ?_
      subst ht
      have hn' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) (lv (nm "n")) = some (.val (.word n)) :=
        ev_lv' (ReceiptSmallHash.length_set (by decide) hn1 _)
      have hi' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) (lv (nm "i")) = some (.val (.word 0#64)) :=
        ev_lv' (lk_set_self _ _ _)
      have hsub : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1)
          (.op .sub [lv (nm "n"), lv (nm "i")]) = some (.val (.word (n - 0#64))) := ev_sub2 hn' hi'
      rw [hsub] at hvr; cases hvr
      refine (kTail_fast135 (n := n) hsmall).pre ?_
      intro u _ hu; subst hu
      simpa using lk_set_self (setVarHOLFinite (nm "i") (.val (.word 0#64)) s1) (nm "rem") (.val (.word (n - 0#64)))
  exact hbody s hctx hnloc hgood

def senderAddrBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "h") .one (nm "alloc") [cw 32]
      (.seq (callD (nm "keccak256") [.op .add [lv (nm "pubkey65"), cw 1], cw 64, lv (nm "h")])
        (.seq (callD (nm "memcpy") [lv (nm "out20"), .op .add [lv (nm "h"), cw 12], cw 20])
          (.seq (callD (nm "heap_release") [lv (nm "mark")])
            (.return (cw 0))))))

theorem code_sender_addr : guestCode (nm "sender_address_from_public_key") =
    some ([(nm "pubkey65", .one), (nm "out20", .one)], senderAddrBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_sender_address_from_public_key =
      (nm "sender_address_from_public_key", [(nm "pubkey65", .one), (nm "out20", .one)], senderAddrBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 341) (by decide)) ⟨_, rfl⟩ h

abbrev bSenderAddrFast : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + ((1 + Copy.Tiny.splitCopy 20 + 0) + ((1 + 0 + 0) + 0))))

theorem sender_address_cost_fast :
    CalleeCost σ guestCtx (nm "sender_address_from_public_key") bSenderAddrFast := by
  have cHeapMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have cAlloc2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have cHeapRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_sender_addr] at hc
  have hact : actual = senderAddrBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold senderAddrBody bSenderAddrFast
  refine Spec.Mpt.costP_decCall cHeapMark (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
  refine Spec.Mpt.costP_decCall cAlloc2 (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD keccak_short135_cost fun _ _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, hc2, h2⟩ := evs_cons_inv h1
    rw [ev_cw] at hc2; cases hc2
    exact ⟨BitVec.ofNat 64 64, rfl, by decide⟩
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cHeapRel (by intro _ _ _ _ h; cases h)) (cost_return _)))
    refine Inv.costP_callD (Copy.Tiny.memcpy_split (M := 20) (by decide) guestCtx_code) fun _ _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [ev_cw] at hc3; cases hc3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩

#eval ("rebTinyPrice 32", rebTinyPrice 32)
#eval ("bPutU256Tiny", bPutU256Tiny)
#eval ("bAplFast", bAplFast)
#eval ("bAlplFast", bAlplFast)
#eval ("bTxEncodeBoundFast", bTxEncodeBoundFast)
#eval ("bTxPutAlUltra", bTxPutAlUltra)
#eval ("bTxPutAuthUltra", bTxPutAuthUltra)
#eval ("bSenderAddrFast", bSenderAddrFast)
#print axioms rlp_encode_bytes_tiny_cost
#print axioms tx_put_u256_cost_tiny
#print axioms access_list_payload_len_cost_fast
#print axioms auth_list_payload_len_cost_fast
#print axioms tx_encode_bound_cost_fast
#print axioms tx_put_access_list_cost_ultra
#print axioms tx_put_authorizations_cost_ultra
#print axioms sender_address_cost_fast

end InitECandidate.Solver.Wave4.TxPutUltraFast
