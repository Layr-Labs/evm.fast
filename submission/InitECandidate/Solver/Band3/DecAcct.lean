import InitECandidate.Solver.Walk.HP14
import InitECandidate.Solver.Rlp.Slices2
import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Spec.Mpt.Decode.Foot
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Bounded cost of `decode_account_from_leaf`

In `decode_account_from_leaf(p, n, acct_out)`, the two byte-decoding loops are explicitly guarded:
- `if 8 <+ f0.2 { mpt_fail(21) }; while i <+ f0.2 { ... }` (`f0.2 ≤ 8`, ≤ 9 iterations)
- `if 32 <+ f1.2 { mpt_fail(22) }; ...; while i <+ f1.2 { ... }` (`f1.2 ≤ 32`, ≤ 33 iterations)

Bounding those two loops instead of `2^64 + 1` drops `decode_account_from_leaf` from
`3.69 × 10^19` down to `~1.43 × 10^14`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Dec

variable {σ : Type}

/-! ## The AST -/

private def sh4 : ShapeHOL := .comb [.one, .one, .one, .one]
private def sh2 : ShapeHOL := .comb [.one, .one]

private def ldA0 (k : Nat) : ExpHOL 64 :=
  .load .one (.op .add [lv (nm "arr"), .panop .mul [cw k, cw 16]])
private def ldA8 (k : Nat) : ExpHOL 64 :=
  .load .one (.op .add [lv (nm "arr"), .panop .mul [cw k, cw 16], cw 8])

def daLoop1Body : ProgHOL 64 :=
  .seq (.assign .local (nm "nonce") (.op .or [.shift .lsl (lv (nm "nonce")) (cw 8),
      .loadByte (.op .add [.rfield 1 (lv (nm "f0")), lv (nm "i")])]))
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

def daLoop1Cond : ExpHOL 64 := .cmp .lower (lv (nm "i")) (.rfield 2 (lv (nm "f0")))

def daLoop2Body : ProgHOL 64 :=
  .dec (nm "pos") .one (.op .sub [.op .sub [.rfield 2 (lv (nm "f1")), cw 1], lv (nm "i")])
    (.dec (nm "lp") .one (.op .add [lv (nm "acct_out"), cw 8,
        .panop .mul [.shift .lsr (lv (nm "pos")) (cw 3), cw 8]])
      (.seq (.store (lv (nm "lp")) (.op .or [.load .one (lv (nm "lp")),
          .shift .lsl (.loadByte (.op .add [.rfield 1 (lv (nm "f1")), lv (nm "i")]))
            (.panop .mul [.op .and [lv (nm "pos"), cw 7], cw 8])]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

def daLoop2Cond : ExpHOL 64 := .cmp .lower (lv (nm "i")) (.rfield 2 (lv (nm "f1")))

def daTail : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.rfield 2 (lv (nm "f2"))) (cw 0))
      (.store (.op .add [lv (nm "acct_out"), cw 40]) (.var .global (nm "empty_trie_root")))
      (.seq (.ite (.cmp .notEqual (.rfield 2 (lv (nm "f2"))) (cw 32)) (callD (nm "mpt_fail") [cw 23]) .skip)
        (.store (.op .add [lv (nm "acct_out"), cw 40]) (.rfield 1 (lv (nm "f2"))))))
    (.seq (.ite (.cmp .equal (.rfield 2 (lv (nm "f3"))) (cw 0))
        (.store (.op .add [lv (nm "acct_out"), cw 48]) (.var .global (nm "empty_code_hash")))
        (.seq (.ite (.cmp .notEqual (.rfield 2 (lv (nm "f3"))) (cw 32)) (callD (nm "mpt_fail") [cw 24]) .skip)
          (.store (.op .add [lv (nm "acct_out"), cw 48]) (.rfield 1 (lv (nm "f3"))))))
      (.return (cw 0)))

def daAfterF : ProgHOL 64 :=
  .seq (.ite (.cmp .notEqual (.op .or [.rfield 0 (lv (nm "f0")), .rfield 0 (lv (nm "f1")),
        .rfield 0 (lv (nm "f2")), .rfield 0 (lv (nm "f3"))]) (cw 0))
      (callD (nm "mpt_fail") [cw 20]) .skip)
    (.seq (.ite (.cmp .lower (cw 8) (.rfield 2 (lv (nm "f0")))) (callD (nm "mpt_fail") [cw 21]) .skip)
      (.dec (nm "nonce") .one (cw 0)
        (.dec (nm "i") .one (cw 0)
          (.seq (.while daLoop1Cond daLoop1Body)
            (.seq (.store (.op .add [lv (nm "acct_out"), cw 0]) (lv (nm "nonce")))
              (.seq (.ite (.cmp .lower (cw 32) (.rfield 2 (lv (nm "f1")))) (callD (nm "mpt_fail") [cw 22]) .skip)
                (.seq (callD (nm "memzero") [.op .add [lv (nm "acct_out"), cw 8], cw 32])
                  (.seq (.assign .local (nm "i") (cw 0))
                    (.seq (.while daLoop2Cond daLoop2Body) daTail)))))))))

def daBody : ProgHOL 64 :=
  .dec (nm "it") sh4 (.rstruct [cw 0, cw 0, cw 0, cw 0])
    (.dec (nm "e") .one (cw 0)
      (.seq (.call (some (some (.local, nm "it"), some (nm "RlpErr", nm "e", callD (nm "mpt_fail") [cw 20])))
          (nm "rlp_decode_fully") [lv (nm "p"), lv (nm "n")])
        (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 1)) (callD (nm "mpt_fail") [cw 20]) .skip)
          (.decCall (nm "sl") sh2 (nm "rlp_list_to_slices") [.rfield 1 (lv (nm "it")), .rfield 2 (lv (nm "it"))]
            (.seq (.ite (.cmp .notEqual (.rfield 1 (lv (nm "sl"))) (cw 4)) (callD (nm "mpt_fail") [cw 20]) .skip)
              (.dec (nm "arr") .one (.rfield 0 (lv (nm "sl")))
                (.decCall (nm "f0") sh4 (nm "rlp_item") [ldA0 0, ldA8 0]
                  (.decCall (nm "f1") sh4 (nm "rlp_item") [ldA0 1, ldA8 1]
                    (.decCall (nm "f2") sh4 (nm "rlp_item") [ldA0 2, ldA8 2]
                      (.decCall (nm "f3") sh4 (nm "rlp_item") [ldA0 3, ldA8 3] daAfterF))))))))))

def params_da : List (MlS × ShapeHOL) := [(nm "p", .one), (nm "n", .one), (nm "acct_out", .one)]

theorem entry_da : fnEntry Guest.Software.guestFn_decode_account_from_leaf =
    (nm "decode_account_from_leaf", params_da, daBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_da : guestCode (nm "decode_account_from_leaf") = some (params_da, daBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 293) (by decide)) ⟨_, rfl⟩
    entry_da

/-! ## Helper: guarded loop `while i <+ f.2` with `f.2 ≤ cap` -/

private theorem loop_rfield_cost {f : MlS} {cap : Nat} {body : ProgHOL 64}
    (hcap : cap < 2 ^ 64)
    (hb : Cost σ guestCtx body 0)
    (hkeep : keepsB f body = true)
    (hstep : stepsB (nm "i") true body = true)
    {vs : List (ValueHOL 64)} {N : BitVec 64} (hN : vs[2]? = some (.val (.word N))) (hNle : N.toNat ≤ cap) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup f = some (.rStruct vs) ∧
        s.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))))
      (.while (.cmp .lower (lv (nm "i")) (.rfield 2 (lv f))) body)
      ((cap + 1) * (0 + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup f = some (.rStruct vs) ∧
    ∃ iv : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word iv)) ∧ iv.toNat ≤ N.toNat
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s => N.toNat - (wl s (nm "i")).toNat
  refine Inv.CostP.pre (Inv.costP_while (I := I) μ cap (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb) ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨hf, iv, hi, hiv⟩, hc⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; cases ha
    rw [ev_rfield (by rw [ev_lv]; exact hf), hN] at hb'; cases hb'
    have hlt : iv.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hf' := keepsB_sound (σ := σ) f body hkeep s (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    exact ⟨hf'.trans hf, iv + BitVec.ofNat 64 1, hi', by omega⟩
  · intro s _ ⟨_, _, _, _⟩ _; unfold μ; omega
  · intro k s _ ⟨⟨hf, iv, hi, hiv⟩, hc, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; cases ha
    rw [ev_rfield (by rw [ev_lv]; exact hf), hN] at hb'; cases hb'
    have hlt : iv.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    unfold μ at hk ⊢
    rw [wl_of hi] at hk
    rw [wl_of hi', hinc]
    omega
  · rintro s _ ⟨hf, hi⟩
    exact ⟨hf, BitVec.ofNat 64 0, hi, Nat.zero_le _⟩

/-! ## Callee cost of `decode_account_from_leaf` -/

abbrev bRdf14 : Nat := 25838523259148
abbrev bRi14 : Nat := 25838523259146
abbrev bLs14 : Nat := Rlp.lsP2
abbrev bMz23 : Nat := CopyS.copyPriceT

abbrev decAcctP : Nat :=
  (1 + bRdf14 + 1) + (1 + (1 + bLs14 + (1 + (1 + bRi14 + (1 + bRi14 + (1 + bRi14 + (1 + bRi14 +
    (1 + (1 + ((8 + 1) * (0 + 1) + (0 + (1 + ((1 + bMz23 + 0) + (0 + ((32 + 1) * (0 + 1) + 2)))))))))))))))

theorem decAcct_cost : CalleeCost σ guestCtx (nm "decode_account_from_leaf") decAcctP := by
  have cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 :=
    CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_mpt_fail)
      stateSound_empty
      (declPair_valid
        (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩)
      (by decide_cbv)
  have cRdf : CalleeCost σ guestCtx (nm "rlp_decode_fully") bRdf14 :=
    calleeCost_of_tbl (Walk.HChunk.hd14_sound (σ := σ)).1 rfl
  have cRi : CalleeCost σ guestCtx (nm "rlp_item") bRi14 :=
    calleeCost_of_tbl (Walk.HChunk.hd14_sound (σ := σ)).1 rfl
  have cLs : CalleeCost σ guestCtx (nm "rlp_list_to_slices") bLs14 := Rlp.ls_callee2
  have cMz : CalleeCost σ guestCtx (nm "memzero") bMz23 := CopyS.memzero_costT
  have hG : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  have hTail : Cost σ guestCtx daTail 2 := by
    unfold daTail
    exact (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _)))
      (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _))) (cost_return _))).mono (by omega)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_da hl
  refine Inv.cost_of_costP_true ?_
  unfold daBody decAcctP
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (cost_call (Bh := 1) cRdf (by
      intro _ _ _ _ h; simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨-, -, -, rfl⟩ := h
      exact (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h'; cases h')).mono (by omega))))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (hG _ _)) (fun _ _ _ _ _ => trivial) ?_
  refine Band.costP_decCallT cLs fun _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (hG _ _)) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  -- `f0 = rlp_item(...)`: record `f0`'s shape
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cRi)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s0 _ _ _ _ _ v0 st0 _ _ hsh0
  obtain ⟨ws0, hws0, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh0
  match ws0, hws0 with
  | [a0, b0, c0, d0], _ =>
  -- `f1 = rlp_item(...)`: record `f1`'s shape
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cRi)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s1 _ hs1 _ _ _ v1 st1 _ _ hsh1
  subst hs1
  obtain ⟨ws1, hws1, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh1
  match ws1, hws1 with
  | [a1, b1, c1, d1], _ =>
  refine Band.costP_decCallT cRi fun s2 _ hs2 v2 st2 => ?_
  subst hs2
  refine Band.costP_decCallT cRi fun s3 _ hs3 v3 st3 => ?_
  subst hs3
  let sf := setVarHOLFinite (nm "f3") v3 { st3 with locals := (setVarHOLFinite (nm "f2") v2
    { st2 with locals := (setVarHOLFinite (nm "f1") (wv [a1, b1, c1, d1])
      { st1 with locals := (setVarHOLFinite (nm "f0") (wv [a0, b0, c0, d0])
        { st0 with locals := s0.locals }).locals }).locals }).locals }
  have hf0 : sf.locals.lookup (nm "f0") = some (wv [a0, b0, c0, d0]) := by
    simp only [sf]; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
    exact lk_set_self _ _ _
  have hf1 : sf.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) := by
    simp only [sf]; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  let HasF : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup (nm "f0") = some (wv [a0, b0, c0, d0]) ∧
    t.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1])
  refine Inv.CostP.pre (P := HasF) ?_ (fun t _ ht => by subst ht; exact ⟨hf0, hf1⟩)
  unfold daAfterF
  -- guard 0: `f0.0 | f1.0 | f2.0 | f3.0 != 0`
  refine Inv.costP_seq (R := HasF) (Inv.costP_of_cost (hG _ _))
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
  -- guard 1: `8 <+ f0.2`
  refine Inv.costP_seq (R := fun t => HasF t ∧ c0.toNat ≤ 8) (Inv.costP_of_cost (hG _ _)) ?_ ?_
  · refine hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ t _ _ ⟨_, hF, hc0⟩ _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc0
    rw [ev_cw] at hx; cases hx
    rw [ev_rfield (by rw [ev_lv]; exact hF.1)] at hy
    simp only [List.map, List.getElem?_cons_succ, List.getElem?_cons_zero] at hy
    cases hy
    have hle : c0.toNat ≤ (BitVec.ofNat 64 8).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy; omega
    exact ⟨hF, by simpa using hle⟩
  refine Inv.costP_dec fun t _ ⟨hF, hc0⟩ _ _ _ => ?_
  refine Inv.costP_dec fun t1 _ ht1 vi hvi _ => ?_
  subst ht1; rw [ev_cw] at hvi; cases hvi
  have hB1 : Cost σ guestCtx daLoop1Body 0 := by
    unfold daLoop1Body; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
  have hKeepF1_L1 : keepsB (nm "f1") (.while daLoop1Cond daLoop1Body) = true := by decide_cbv
  -- Loop 1: `while i <+ f0.2`
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1])) ?_ ?_ ?_
  · refine Inv.CostP.pre (loop_rfield_cost (f := nm "f0") (cap := 8) (by decide) hB1 (by decide_cbv) (by decide_cbv)
      (vs := [.val (.word a0), .val (.word b0), .val (.word c0), .val (.word d0)]) (N := c0) rfl hc0) ?_
    rintro u _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.1, lk_set_self _ _ _⟩
  · intro u _ hu _ hn
    subst hu
    rw [keepsB_sound (σ := σ) (nm "f1") _ hKeepF1_L1 _ (Or.inl hn)]
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.2
  -- Store nonce (keeps `f1`)
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]))
    (Inv.costP_of_cost (cost_store _ _))
    (hoare_store fun _ _ h _ _ _ _ _ _ _ => h) ?_
  -- guard 2: `32 <+ f1.2`
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (hG _ _)) ?_ ?_
  · refine hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ u _ _ ⟨_, hf1u, hc1⟩ _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc1
    rw [ev_cw] at hx; cases hx
    rw [ev_rfield (by rw [ev_lv]; exact hf1u)] at hy
    simp only [List.map, List.getElem?_cons_succ, List.getElem?_cons_zero] at hy
    cases hy
    have hle : c1.toNat ≤ (BitVec.ofNat 64 32).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy; omega
    exact ⟨hf1u, by simpa using hle⟩
  -- `memzero(acct_out + 8, 32)` (keeps locals, so keeps `f1`)
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (cost_call (Bh := 0) cMz (by intro _ _ _ _ h; cases h)))
    (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ _ => h) ?_
  -- `i = 0`
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧
      u.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun _ _ ⟨hf1u, hc1⟩ v hv _ _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hf1u, lk_set_self _ _ _, hc1⟩
  -- Loop 2: `while i <+ f1.2` + `daTail`
  have hB2 : Cost σ guestCtx daLoop2Body 0 := by
    unfold daLoop2Body
    exact (cost_dec (cost_dec (cost_seq (cost_store _ _) (cost_assign _ _ _)))).mono (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)
  intro u hu ⟨hf1u, hiu, hc1⟩
  exact loop_rfield_cost (f := nm "f1") (cap := 32) (by decide) hB2 (by decide_cbv) (by decide_cbv)
    (vs := [.val (.word a1), .val (.word b1), .val (.word c1), .val (.word d1)]) (N := c1) rfl hc1 u hu ⟨hf1u, hiu⟩

#eval ("decAcctP", decAcctP)

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.decAcct_cost
