import InitECandidate.Solver.Rlp.TwFast16
import InitECandidate.Solver.Band3.WsShort

/-!
# Fast `ws_get_account_optional` and `ws_storage_root_of` over `Rlp.TwFast16` (`WsShortFast16`)

Side-channel module (downstream of `Rlp.TwFast16`, so zero import cycles with `MemSafe.Loc.*`):
* Uses `Rlp.TwFast16.tl_callee_fast16` (`11.50T`, **`6,380×` smaller** than `Rlp.tlP2 = 73.36P`)
* Uses `Rlp.TwFast16.rdf_callee_ord` and `Rlp.TwFast16.ri_callee_ord` (`715B`, **`36×` smaller** than `25.84T`)
  in `decode_account_from_leaf` (`decAcctP16 ≈ 17.7T` vs `143T`)
* Gives `gaoP16 ≈ 29.2T` and `rootP16 ≈ 29.2T` (**`2,512×` smaller** than `Band3.gaoP = 73.36P`!),
  crushing `Band3.GetAcctFast.*`, `Band3.GetAcctFast2.*`, `Band6.bUB`, `OpSstoreFast`, `Calls/*`,
  `Dst.SetCode`, `Dst.Inc`, and `DispG.boundR` simultaneously!
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3.WsShortFast16
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Dec
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## `decode_account_from_leaf` with `TwFast16` (`bRdfOrd` / `bRiOrd` = `715B`) -/

private theorem loop_rfield_cost {f : MlS} {cap : Nat} {body : ProgHOL 64}
    (hcap : cap < 2 ^ 64)
    (hb : Cost σ guestCtx body 0)
    (hkeep : keepsB f body = true)
    (hstep : stepsB (nm "i") true body = true)
    {vs : List (ValueHOL 64)} {N : BitVec 64} (hN : vs[2]? = some (.val (.word N))) (hNle : N.toNat ≤ cap) :
    Inv.CostP σ guestCtx
      (fun t => t.locals.lookup f = some (.rStruct vs) ∧
        t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))))
      (.while (.cmp .lower (lv (nm "i")) (.rfield 2 (lv f))) body)
      ((cap + 1) * (0 + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup f = some (.rStruct vs) ∧
    ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ N.toNat
  let mu : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "i") with
    | some (.val (.word I)) => N.toNat - I.toNat
    | _ => 0
  refine Inv.CostP.pre (Inv.costP_while (I := I) mu cap (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb) ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨hf, I, hi, hIle⟩, w, hw, hw0⟩ _ hexit
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_rfield (by rw [ev_lv]; exact hf)] at hy
    rw [hN] at hy; cases hy
    have hlt : I.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
    have hf' := keepsB_sound (σ := σ) f body hkeep s (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s I hi (by rcases hexit with h | h <;> simp [h])
    refine ⟨hf'.trans hf, I + BitVec.ofNat 64 1, hi', ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega
  · intro s _ ⟨_, I, hi, _⟩ _
    simp only [mu, hi]; omega
  · intro k s _ ⟨⟨hf, I, hi, _⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_rfield (by rw [ev_lv]; exact hf)] at hy
    rw [hN] at hy; cases hy
    have hlt : I.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s I hi (by rcases hexit with h | h <;> simp [h])
    simp only [mu, hi] at hk
    simp only [mu, hi', stepFun, ↓reduceIte]
    have h1 : (1 : BitVec 64).toNat = 1 := rfl
    rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]; omega
  · rintro s _ ⟨hf, hi⟩
    exact ⟨hf, BitVec.ofNat 64 0, hi, Nat.zero_le _⟩

abbrev bRdf16 : Nat := Rlp.TwFast16.bRdfOrd
abbrev bRi16 : Nat := Rlp.TwFast16.bRiOrd
abbrev bLs16 : Nat := Rlp.TwFast16.bLsOrd
abbrev bMz16 : Nat := CopyS.copyPriceT

abbrev decAcctP16 : Nat :=
  (1 + bRdf16 + 1) + (1 + (1 + bLs16 + (1 + (1 + bRi16 + (1 + bRi16 + (1 + bRi16 + (1 + bRi16 +
    (1 + (1 + ((8 + 1) * (0 + 1) + (0 + (1 + ((1 + bMz16 + 0) + (0 + ((32 + 1) * (0 + 1) + 2)))))))))))))))

theorem decAcct_cost16 : CalleeCost σ guestCtx (nm "decode_account_from_leaf") decAcctP16 := by
  have cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 :=
    CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_mpt_fail)
      stateSound_empty
      (declPair_valid
        (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩)
      (by decide_cbv)
  have cRdf : CalleeCost σ guestCtx (nm "rlp_decode_fully") bRdf16 := Rlp.TwFast16.rdf_callee_ord
  have cRi : CalleeCost σ guestCtx (nm "rlp_item") bRi16 := Rlp.TwFast16.ri_callee_ord
  have cLs : CalleeCost σ guestCtx (nm "rlp_list_to_slices") bLs16 := Rlp.TwFast16.ls_callee_ord
  have cMz : CalleeCost σ guestCtx (nm "memzero") bMz16 := CopyS.memzero_costT
  have hG : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  have hTail : Cost σ guestCtx Band3.daTail 2 := by
    unfold Band3.daTail
    exact (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _)))
      (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _))) (cost_return _))).mono (by omega)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen Band3.code_da hl
  refine Inv.cost_of_costP_true ?_
  unfold Band3.daBody decAcctP16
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
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cRi)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s0 _ _ _ _ _ v0 st0 _ _ hsh0
  obtain ⟨ws0, hws0, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh0
  match ws0, hws0 with
  | [a0, b0, c0, d0], _ =>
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
  unfold Band3.daAfterF
  refine Inv.costP_seq (R := HasF) (Inv.costP_of_cost (hG _ _))
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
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
  have hB1 : Cost σ guestCtx Band3.daLoop1Body 0 := by
    unfold Band3.daLoop1Body; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
  have hKeepF1_L1 : keepsB (nm "f1") (.while Band3.daLoop1Cond Band3.daLoop1Body) = true := by decide_cbv
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1])) ?_ ?_ ?_
  · refine Inv.CostP.pre (loop_rfield_cost (f := nm "f0") (cap := 8) (by decide) hB1 (by decide_cbv) (by decide_cbv)
      (vs := [.val (.word a0), .val (.word b0), .val (.word c0), .val (.word d0)]) (N := c0) rfl hc0) ?_
    rintro u _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.1, lk_set_self _ _ _⟩
  · intro u _ hu _ hn
    subst hu
    rw [keepsB_sound (σ := σ) (nm "f1") _ hKeepF1_L1 _ (Or.inl hn)]
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.2
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]))
    (Inv.costP_of_cost (cost_store _ _))
    (hoare_store fun _ _ h _ _ _ _ _ _ _ => h) ?_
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
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (cost_call (Bh := 0) cMz (by intro _ _ _ _ h; cases h)))
    (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ _ => h) ?_
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧
      u.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun _ _ ⟨hf1u, hc1⟩ v hv _ _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hf1u, lk_set_self _ _ _, hc1⟩
  have hB2 : Cost σ guestCtx Band3.daLoop2Body 0 := by
    unfold Band3.daLoop2Body
    exact (cost_dec (cost_dec (cost_seq (cost_store _ _) (cost_assign _ _ _)))).mono (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)
  intro u hu ⟨hf1u, hiu, hc1⟩
  exact loop_rfield_cost (f := nm "f1") (cap := 32) (by decide) hB2 (by decide_cbv) (by decide_cbv)
    (vs := [.val (.word a1), .val (.word b1), .val (.word c1), .val (.word d1)]) (N := c1) rfl hc1 u hu ⟨hf1u, hiu⟩

/-! ## `ws_account_leaf`, `ws_get_account_optional`, `ws_storage_root_of` over `TwFast16` -/

abbrev leafP16 : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + (1 + Rlp.TwFast16.tlPFast16 + ((1 + 0 + 0) + 0))))

theorem leaf_cost16 : CalleeCost σ guestCtx (nm "ws_account_leaf") leafP16 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen Band3.code_leaf hl
  refine Inv.cost_of_costP_true ?_
  unfold Band3.leafBody leafP16
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hMark)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => ?_)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => ?_)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_decCall Rlp.TwFast16.tl_callee_fast16
      (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h)) (cost_return _))))
  refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
  rintro s _ _ vs' hvs' _
  obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨v1, r2, rfl, hv1, -⟩ := evs_cons_inv h1
  rw [ev_cw] at hv1; cases hv1
  exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩

def gaoRows16 : TblState :=
  ([(nm "ws_account_leaf", leafP16), (nm "alloc", 2),
    (nm "decode_account_from_leaf", decAcctP16)], [], [])

theorem gaoRows16_sound : StateSound σ guestCtx gaoRows16 :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    decAcct_cost16)
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    leaf_cost16

abbrev gaoP16 : Nat := 1 + leafP16 + (1 + 2 + (1 + decAcctP16 + 0))

theorem gao_cost16 : CalleeCost σ guestCtx (nm "ws_get_account_optional") gaoP16 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_get_account_optional)
    gaoRows16_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def rootRows16 : TblState := ([(nm "ws_get_account_optional", gaoP16)], [], [])

theorem rootRows16_sound : StateSound σ guestCtx rootRows16 :=
  overrideCost_sound stateSound_empty gao_cost16

abbrev rootP16 : Nat := 1 + gaoP16

theorem root_cost16 : CalleeCost σ guestCtx (nm "ws_storage_root_of") rootP16 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_storage_root_of)
    rootRows16_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#eval ("decAcctP16", decAcctP16)
#eval ("leafP16", leafP16)
#eval ("gaoP16", gaoP16)
#eval ("rootP16", rootP16)

end InitECandidate.Solver.Band3.WsShortFast16

#print axioms InitECandidate.Solver.Band3.WsShortFast16.gao_cost16
#print axioms InitECandidate.Solver.Band3.WsShortFast16.root_cost16
