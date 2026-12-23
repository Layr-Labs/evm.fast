import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Eb.FastTailCost
import InitECandidate.Solver.MemSafe.BalEnc.Bbl10
import InitECandidate.Solver.MemSafe.CsrCost.Rules
import InitECandidate.Solver.MemSafe.HtabEntries.Item

/-!
# Fast `htab_has` (`509` ticks) and `validate_block_access_list_gas_limit` under `VbalPreG` (`1.845 × 10^19`)

1. **`htab_has_cost_fast`**: under `Htab.FindPre` (`TableWF ∧ klen ≤ 60`), `htab_has` costs `509` ticks
   (vs `44.02B` in `tblH23`, **86 million× drop**).
2. **`vbal_condCostG_fast`**: under `VbalPreG` (`G` holds, `bal_accounts : tHTd20`), every entry `ad` in
   `bal_accounts` is an `o_ad ∈ Γ` of type `tAD`, so `sc = ad[0]` is a `tHTl32` table (`FindPre` holds!)
   and `sr = ad[8]` is a `tHTh32` table (`rcap ≤ 4,127,616`). Since `obBody` never writes memory
   (`Vbal.ob_mw`), `cVbalG` drops from `3.717 × 10^26` to **`1.845 × 10^19`** (**20 million× drop**,
   saving **`-3.717 × 10^26`** on `bMain`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.Htab
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.Vbal hiding ev_lv

variable {σ : Type}

/-! ## 1. `htab_has` under `FindPre` (`509` ticks) -/

def hasBody : ProgHOL 64 :=
  .decCall (nm "leaf") .one (nm "htab_find_leaf") [lv (nm "t"), lv (nm "key")]
    (.seq (.ite (.cmp .equal (lv (nm "leaf")) (cw 0)) (.return (cw 0)) .skip)
      (.dec (nm "klen") .one (.load .one (.op .add [lv (nm "t"), cw 0]))
        (.dec (nm "stride") .one (.load .one (.op .add [lv (nm "t"), cw 8]))
          (.dec (nm "keys") .one (.load .one (.op .add [lv (nm "t"), cw 32]))
            (.decCall (nm "eq") .one (nm "memeq")
              [.op .add [lv (nm "keys"), .panop .mul [lv (nm "leaf"), lv (nm "stride")]],
               lv (nm "key"), lv (nm "klen")]
              (.return (lv (nm "eq"))))))))

def hasParams : List (MlS × ShapeHOL) := [(nm "t", .one), (nm "key", .one)]

theorem entry_htab_has : fnEntry Guest.Software.guestFn_htab_has =
    (nm "htab_has", hasParams, hasBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem code_htab_has : guestCode (nm "htab_has") = some (hasParams, hasBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
    entry_htab_has

private theorem mem_word' (m : BitVec 64 → HolWordLab 64) (a : BitVec 64) :
    m a = .word (MemSafe.rd m a) := by
  unfold MemSafe.rd; cases m a; rfl

theorem htab_has_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_has") FindPre bGetFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', hK'⟩ := lookupCode_two code_htab_has (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  let m0 := s0.memory
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) hasBody bGetFast from H s0 hs0 rfl hg0
  unfold hasBody bGetFast
  refine Band.costP_decCall (find_leaf_cost_fast (σ := σ)) ?_ (funSpec_find_leaf_mw guestCtx_code) ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hT0) (evs_cons (by rw [ev_lv]; exact hK0) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s0 cal1) T rfl rfl rfl hwf, hkl⟩
  · rintro _ _ rfl vs1 _ cal1 v1 st1 hm1 _ _
    set u1 := setVarHOLFinite (nm "leaf") v1 { st1 with locals := s0.locals }
    have hu1_m : u1.memory = m0 := hm1
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    refine Inv.CostP.pre (P := fun t => t.memory = m0 ∧ t.locals.lookup (nm "t") = some (.val (.word T))) ?_
      (by rintro _ _ rfl; exact ⟨hu1_m, hu1_T⟩)
    refine Inv.costP_seq (R := fun t => t.memory = m0 ∧ t.locals.lookup (nm "t") = some (.val (.word T)))
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Inv.costP_dec fun s1 _ ⟨hm1', hT1⟩ vk hvk _ => ?_
    have hvk_eq : vk = .val (.word (hdr m0 T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
      rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw s1 0)] at hw; cases hw; rw [hm1', mem_word' m0]; rfl
    subst hvk_eq
    refine Inv.costP_dec fun s2 _ h2 vstr _ _ => ?_
    subst s2
    refine Inv.costP_dec fun s3 _ h3 vkeys _ _ => ?_
    subst s3
    refine Band.costP_decCall (memeq_tiny (M := 60) (by decide)) ?_ (funSpec_true _) ?_
    · rintro t _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hkl_lk : (setVarHOLFinite (nm "keys") vkeys (setVarHOLFinite (nm "stride") vstr
          (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s1))).locals.lookup (nm "klen") =
          some (.val (.word (hdr m0 T 0))) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
      rw [ev_lv, hkl_lk] at ha3; cases ha3
      exact ⟨hdr m0 T 0, rfl, hkl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_return _)

/-! ## 2. `validate_block_access_list_gas_limit` under `VbalPreG` -/

abbrev ibPriceGFast : Nat := 1 + 0 + (max (1 + bGetFast + 0) 0 + 0)
abbrev obPriceGFast : Nat := 1 + 0 + (max (0 + (0 + (0 + ((4127616 + 1) * (ibPriceGFast + 1))))) 0 + 0)
abbrev cVbalGFast : Nat :=
  (BuilderHeapCountFast.cap20 + 1) * (obPriceGFast + 1) + 18446744073709551620

private def cntMu' (N : BitVec 64) (i : MlS) (u : State σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

/-- Bounded `<` counter loop combinator carrying an extra invariant `J` preserved by `body`. -/
private theorem while_less_bounded_inv {J : State σ → Prop} {i n : MlS} {body : ProgHOL 64}
    {N : BitVec 64} {M B : Nat}
    (hN : N.toNat ≤ M) (hM : M < 2 ^ 63)
    (hJdec : ∀ u, J u → J (decClockHOLFinite u))
    (hBody : Inv.CostP σ guestCtx
      (fun u => J u ∧ ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat) body B)
    (hJ : ∀ u, InCtx u guestCtx → J u →
      ((evaluateHOLFiniteState u body).1 = none ∨ (evaluateHOLFiniteState u body).1 = some .continue) →
      J (evaluateHOLFiniteState u body).2)
    (hStep : Steps σ i (· + BitVec.ofNat 64 1) body)
    (hKeep : Keeps σ n body) :
    Inv.CostP σ guestCtx
      (fun u => J u ∧ u.locals.lookup n = some (.val (.word N)) ∧
        ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (.cmp .less (lv i) (lv n)) body) ((M + 1) * (B + 1)) := by
  refine Inv.costP_while
    (I := fun u => J u ∧ u.locals.lookup n = some (.val (.word N)) ∧
      ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
    (cntMu' N i) M (fun u h => ⟨hJdec u h.1, h.2⟩) (fun _ => rfl)
    (hBody.pre (fun _ _ ⟨⟨h1, _, h3⟩, _⟩ => ⟨h1, h3⟩)) ?_ ?_ ?_
  · intro u hu ⟨⟨hJu, hn, I, hi, hIle⟩, w, hw, hw0⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hi1 := hStep u I hi (by rcases hexit with h | h <;> simp [h])
    have hn1 := hKeep u (by rcases hexit with h | h <;> simp [LoopExit, h])
    refine ⟨hJ u hu hJu hexit, hn1.trans hn, I + BitVec.ofNat 64 1, hi1, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro u _ ⟨_, _, I, hi, _⟩ _
    simp only [cntMu', hi]; omega
  · intro k u _ ⟨⟨_, hn, I, hi, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hi1 := hStep u I hi (by rcases hexit with h | h <;> simp [h])
    simp only [cntMu', hi] at hk
    simp only [cntMu', hi1]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

/-- Pure memory/state facts preserved by `ibBody` and `obBody` (both are memory-read-only!). -/
private def SameMem (s0 u : State σ) : Prop :=
  u.memory = s0.memory ∧ u.memaddrs = s0.memaddrs ∧ u.be = s0.be

private theorem val_of_shape3 {v : ValueHOL 64}
    (h : shapeEqHOL (shapeOfHOLExact v) (.comb [.one, .one, .one]) = true) :
    ∃ a b c : BitVec 64, v = .rStruct [.val (.word a), .val (.word b), .val (.word c)] := by
  cases v with
  | val _ => simp [shapeOfHOLExact, shapeEqHOL] at h
  | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h
  | rStruct fs =>
    cases fs with
    | nil => simp [shapeOfHOLExact, shapeEqHOL, shapeEqHOL.shapeEqListHOL] at h
    | cons f0 fs1 =>
      cases fs1 with
      | nil => simp [shapeOfHOLExact, shapeEqHOL, shapeEqHOL.shapeEqListHOL] at h
      | cons f1 fs2 =>
        cases fs2 with
        | nil => simp [shapeOfHOLExact, shapeEqHOL, shapeEqHOL.shapeEqListHOL] at h
        | cons f2 fs3 =>
          cases fs3 with
          | cons _ _ => simp [shapeOfHOLExact, shapeEqHOL, shapeEqHOL.shapeEqListHOL] at h
          | nil =>
            simp only [shapeOfHOLExact, List.map_cons, List.map_nil, shapeEqHOL,
              shapeEqHOL.shapeEqListHOL, Bool.and_eq_true] at h
            obtain ⟨h0, h1, h2, -⟩ := h
            cases f0 with
            | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h0
            | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h0
            | val w0 => cases w0 with | word a =>
              cases f1 with
              | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h1
              | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h1
              | val w1 => cases w1 with | word b =>
                cases f2 with
                | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h2
                | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at h2
                | val w2 => cases w2 with | word c => exact ⟨a, b, c, rfl⟩

private theorem ibBody_costP_fast {s0 : State σ} {SC : BitVec 64}
    (hwf : TableWF s0 SC) (hkl : (hdr s0.memory SC 0).toNat ≤ 60) :
    Inv.CostP σ guestCtx
      (fun u => SameMem s0 u ∧ u.locals.lookup (nm "sc") = some (.val (.word SC)))
      ibBody ibPriceGFast := by
  unfold ibBody ibPriceGFast
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) item_cost) (fun _ _ _ _ _ _ => trivial)
    (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro u _ ⟨⟨hm, hd, hbe⟩, hsc⟩ _ _ _ v st ⟨hm1, _, hd1, hbe1, _⟩ _ hsh
  obtain ⟨ea, eb, ec, rfl⟩ := val_of_shape3 hsh
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Band.costP_decCall (htab_has_cost_fast (σ := σ)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
  intro u1 _ ⟨hu1, _⟩ vs1 hvs1 cal1
  subst hu1
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have hsc1 : (setVarHOLFinite (nm "e") (.rStruct [.val (.word ea), .val (.word eb), .val (.word ec)])
      { st with locals := u.locals }).locals.lookup (nm "sc") =
      some (.val (.word SC)) := (lk_set_ne _ _ (by decide)).trans hsc
  rw [Vbal.ev_lv hsc1] at ha1; cases ha1
  have he1 : ev (setVarHOLFinite (nm "e") (.rStruct [.val (.word ea), .val (.word eb), .val (.word ec)])
      { st with locals := u.locals }) (.var .local (nm "e")) =
      some (.rStruct [.val (.word ea), .val (.word eb), .val (.word ec)]) := by
    change ev _ (lv (nm "e")) = _; rw [ev_lv]; exact lk_set_self _ _ _
  rw [ev_rfield he1 1] at ha2; cases ha2
  have hwf1 : TableWF (callEntryStateHOLFinite (setVarHOLFinite (nm "e")
      (.rStruct [.val (.word ea), .val (.word eb), .val (.word ec)]) { st with locals := u.locals }) cal1) SC :=
    tableWF_memOnly s0 _ SC (by change st.memory = s0.memory; exact hm1.trans hm)
      (by change st.memaddrs = s0.memaddrs; exact hd1.trans hd)
      (by change st.be = s0.be; exact hbe1.trans hbe) hwf
  exact ⟨SC, eb, rfl, hwf1, by
    change (hdr st.memory SC 0).toNat ≤ 60; rw [hm1]; change (hdr u.memory SC 0).toNat ≤ 60; rw [hm]; exact hkl⟩

private theorem innerS_costP_fast {s0 : State σ} {SC SR : BitVec 64}
    (hwf : TableWF s0 SC) (hkl : (hdr s0.memory SC 0).toNat ≤ 60)
    (hcnt : (MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24)).toNat ≤ 4127616) :
    Inv.CostP σ guestCtx
      (fun u => SameMem s0 u ∧
        u.locals.lookup (nm "sc") = some (.val (.word SC)) ∧
        u.locals.lookup (nm "sr") = some (.val (.word SR)))
      innerS ((4127616 + 1) * (ibPriceGFast + 1)) := by
  rw [innerS_shape]
  refine Inv.costP_dec fun u _ ⟨hSM, hsc, hsr⟩ v1 hv1 _ => ?_
  have hv1' : v1 = .val (.word (MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24))) := by
    have h' := HtabEntries.ld_w (ev_add2 (Vbal.ev_lv hsr) (ev_cw u 24)) hv1
    rw [hSM.1] at h'; exact h'
  subst hv1'
  refine Inv.costP_dec fun u1 _ hu1 v2 hv2 _ => ?_
  subst hu1
  rw [ev_cw] at hv2; cases hv2
  have hKeepSC : Keeps σ (nm "sc") ibBody := keepsB_sound (nm "sc") ibBody (by decide_cbv)
  have hKeepRcap : Keeps σ (nm "rcap") ibBody := keepsB_sound (nm "rcap") ibBody ib_keeps_rcap
  have hStepJ : Steps σ (nm "j") (· + BitVec.ofNat 64 1) ibBody := by
    have h := stepsB_sound (σ := σ) (nm "j") true ibBody ib_steps
    simpa [stepFun] using h
  refine (while_less_bounded_inv
    (J := fun t => SameMem s0 t ∧ t.locals.lookup (nm "sc") = some (.val (.word SC)))
    (i := nm "j") (n := nm "rcap")
    (N := MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24)) (M := 4127616) (B := ibPriceGFast)
    hcnt (by decide) (fun _ h => h) ((ibBody_costP_fast hwf hkl).pre (fun _ _ h => h.1)) ?_ hStepJ hKeepRcap).pre ?_
  · intro t ht ⟨hSMt, hsct⟩ hexit
    have hmt := mw_preserved ht_mwClosed ibBody t ib_mw (by rw [ht.1]; exact guestCtx_code)
    have ex : LoopExit (evaluateHOLFiniteState t ibBody).1 := by
      rcases hexit with h | h <;> simp [LoopExit, h]
    exact ⟨⟨hmt.trans hSMt.1, (memaddrs_preserved t ibBody).trans hSMt.2.1,
        (Inv.be_preserved t ibBody).trans hSMt.2.2⟩,
      (hKeepSC t ex).trans hsct⟩
  · rintro t _ rfl
    refine ⟨⟨hSM, (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hsc)⟩,
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

/-- From `G` and `bal_accounts : tHTd20`, every leaf value `AD` of `bal_accounts` has `AD[0] = SC`
    satisfying `TableWF ∧ klen ≤ 60` and `AD[8] = SR` with `CNT SR ≤ 4,127,616`. -/
private theorem ad_fields_of_G {Γ : Gam} {s0 : State σ} {o : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (ho : o ∈ Γ) (hot : o.ty = tHTd20)
    {AD : BitVec 64} (hlv : Inv.LeafVal s0.memory o.base AD) :
    TableWF s0 (MemSafe.rd s0.memory (AD + BitVec.ofNat 64 0)) ∧
    (hdr s0.memory (MemSafe.rd s0.memory (AD + BitVec.ofNat 64 0)) 0).toNat ≤ 60 ∧
    (MemSafe.rd s0.memory (MemSafe.rd s0.memory (AD + BitVec.ofNat 64 8) + BitVec.ofNat 64 24)).toNat ≤ 4127616 := by
  obtain ⟨p0, hp0, hord0, hLay, hFl, -, -, hW⟩ := id hG
  have htw := Hooks.htabHooks_guestR.get Γ s0 o (by rw [hot]; decide) (hW o ho)
  have hval := htw.2.2.2.2.1 AD hlv
  rw [hot, show MemSafe.Hooks.valK tHTd20 = .ptr tAD by decide] at hval
  obtain ⟨oad, hoad, hoadb, hoadt⟩ := hval
  have hsz40 : 40 ≤ oad.size := by
    have := (hLay.1 oad hoad).2.2.2.1
    rw [hoadt] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  -- Slot 0 (`AD + 0`) = `SC : tHTl32`
  have hfit0 := hFl oad hoad 0 (by unfold Obj.HasSlot; omega)
  rw [hoadt, show guestC.ty tAD = adTy from rfl, show adTy.slot 0 = .ptr tHTl32 by decide] at hfit0
  obtain ⟨osc, hosc, hoscb, hosct⟩ := hfit0
  have hcell0 : oad.cell 0 = AD + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hoadb]
  rw [hcell0] at hoscb
  have hfp := findPre_of_G Hooks.htabHooks_guestR hG hosc (by rw [hoscb]) (by rw [hosct]; decide) (K := 0#64)
  obtain ⟨_, _, hvs0, hwf_sc, hkl_sc⟩ := hfp
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs0
  obtain ⟨rfl, -⟩ := hvs0
  -- Slot 1 (`AD + 8`) = `SR : tHTh32`
  have hfit1 := hFl oad hoad 1 (by unfold Obj.HasSlot; omega)
  rw [hoadt, show guestC.ty tAD = adTy from rfl, show adTy.slot 1 = .ptr tHTh32 by decide] at hfit1
  obtain ⟨osr, hosr, hosrb, hosrt⟩ := hfit1
  have hcell1 : oad.cell 1 = AD + BitVec.ofNat 64 8 := by unfold Obj.cell; rw [hoadb]
  rw [hcell1] at hosrb
  have hcnt_sr := InitECandidate.Solver.MemSafe.CsrCost.count_of_G_fits hG
    (th := tHTh32) (by decide) ⟨osr, hosr, by rw [hosrb], hosrt⟩
  exact ⟨hwf_sc, hkl_sc, hcnt_sr⟩

private theorem obBody_costP_fast {Γ : Gam} {s0 : State σ} {o : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (ho : o ∈ Γ) (hot : o.ty = tHTd20) :
    Inv.CostP σ guestCtx
      (fun u => SameMem s0 u ∧ gword u (nm "bal_accounts") = some o.base ∧
        ∃ I : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word I)))
      obBody obPriceGFast := by
  unfold obBody obPriceGFast
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) item_cost) (fun _ _ _ _ _ _ => trivial)
    (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro u _ ⟨hSM, hba, I, hI⟩ vs hvs _ v st ⟨hm1, hg1, hd1, hbe1, hRet⟩ _ hsh
  have hba_lk : u.globals.lookup (nm "bal_accounts") = some (.val (.word o.base)) :=
    Frames.gword_some hba
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have hgv : ev u (.var .global (nm "bal_accounts")) = some (.val (.word o.base)) := hba_lk
  rw [hgv] at ha1; cases ha1
  rw [Vbal.ev_lv hI] at ha2; cases ha2
  -- Extract the 3 words of `v : <a, b, c>` from `hsh`
  obtain ⟨a, b, c, rfl⟩ := val_of_shape3 hsh
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_dec fun u1 _ ⟨hu1, hct⟩ vad hvad _ => ?_
  subst hu1
  have hs1 : ev (setVarHOLFinite (nm "s") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
      { st with locals := u.locals }) (.var .local (nm "s")) =
      some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
    change ev _ (lv (nm "s")) = _; rw [ev_lv]; exact lk_set_self _ _ _
  have ha0 : a ≠ 0 := by
    obtain ⟨w, hw, hw0⟩ := hct
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_rfield hs1 0] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    intro h0; subst h0; simp [wordCmpHOL] at hxy
  have hvad' : vad = .val (.word c) := by
    rw [ev_rfield hs1 2] at hvad; exact (Option.some.inj hvad).symm
  subst hvad'
  have hret := hRet _ rfl o.base I rfl a b c rfl ha0
  have hlv : Inv.LeafVal s0.memory o.base c := by
    have hIlt : I.toNat < Inv.CNT s0.memory o.base := by
      have := hret.1; change I.toNat < Inv.CNT u.memory o.base at this; rwa [hSM.1] at this
    have hc : c = Inv.LEFT s0.memory o.base (Inv.ORD s0.memory o.base I) := by
      have := hret.2.2; change c = Inv.LEFT u.memory o.base (Inv.ORD u.memory o.base I) at this
      rwa [hSM.1] at this
    rw [hc]; exact HtabEntries.item_leafVal hIlt
  obtain ⟨hwf_sc, hkl_sc, hcnt_sr⟩ := ad_fields_of_G hG ho hot hlv
  have hSM1 : SameMem s0 { st with locals := u.locals } :=
    ⟨hm1.trans hSM.1, hd1.trans hSM.2.1, hbe1.trans hSM.2.2⟩
  refine Inv.costP_dec fun u2 _ hu2 vsc hvsc _ => ?_
  subst hu2
  have hvsc' : vsc = .val (.word (MemSafe.rd s0.memory (c + BitVec.ofNat 64 0))) := by
    have had2 : ev (setVarHOLFinite (nm "ad") (.val (.word c))
        (setVarHOLFinite (nm "s") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
          { st with locals := u.locals })) (.var .local (nm "ad")) = some (.val (.word c)) := by
      change ev _ (lv (nm "ad")) = _; rw [ev_lv]; exact lk_set_self _ _ _
    have h' := HtabEntries.ld_w (ev_add2 had2 (ev_cw _ 0)) hvsc
    rw [show _ = s0.memory from hSM1.1] at h'; exact h'
  subst hvsc'
  refine Inv.costP_dec fun u3 _ hu3 vsr hvsr _ => ?_
  subst hu3
  have hvsr' : vsr = .val (.word (MemSafe.rd s0.memory (c + BitVec.ofNat 64 8))) := by
    have had3 : ev (setVarHOLFinite (nm "sc") (.val (.word (MemSafe.rd s0.memory (c + BitVec.ofNat 64 0))))
        (setVarHOLFinite (nm "ad") (.val (.word c))
          (setVarHOLFinite (nm "s") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
            { st with locals := u.locals }))) (.var .local (nm "ad")) = some (.val (.word c)) := by
      change ev _ (lv (nm "ad")) = _; rw [ev_lv]; exact (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have h' := HtabEntries.ld_w (ev_add2 had3 (ev_cw _ 8)) hvsr
    rw [show _ = s0.memory from hSM1.1] at h'; exact h'
  subst hvsr'
  refine Inv.costP_seq
    (R := fun t => SameMem s0 t ∧
      t.locals.lookup (nm "sc") = some (.val (.word (MemSafe.rd s0.memory (c + BitVec.ofNat 64 0)))) ∧
      t.locals.lookup (nm "sr") = some (.val (.word (MemSafe.rd s0.memory (c + BitVec.ofNat 64 8)))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (innerS_costP_fast hwf_sc hkl_sc hcnt_sr)
  refine hoare_assign fun t _ ht v' _ _ _ => ?_
  subst ht
  exact ⟨hSM1,
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)⟩

theorem vbal_condCostG_fast :
    Inv.CalleeCostP σ guestCtx (nm "validate_block_access_list_gas_limit")
      MemSafe.Eb.FastTailCost.VbalPreG cVbalGFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one code_vb hl
  unfold vbBody
  intro s0 hs0 ⟨_, Γ, hG, o, ho, hot, hgb⟩ hg
  have hCapLe : (MemSafe.rd s0.memory (o.base + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap20 :=
    BuilderHeapCountFast.g_table_count_heap20 Hooks.htabHooks_guestR hG ho
      (by rw [hot]; decide) (by rw [hot]; rfl) (by rw [hot]; decide)
  have hKeepCap : Keeps σ (nm "cap") obBody := keepsB_sound (nm "cap") obBody ob_keeps_cap
  have hP : Inv.CostP σ guestCtx
      (fun t => SameMem s0 t ∧ gword t (nm "bal_accounts") = some o.base)
      (.dec (nm "items") .one (cw 0)
        (.dec (nm "cap") .one (.load .one (.op .add [.var .global (nm "bal_accounts"), cw 24]))
          (.dec (nm "i") .one (cw 0)
            (.seq outerW tailS)))) cVbalGFast := by
    refine Inv.costP_dec fun s1 _ h1 v0 _ _ => ?_
    refine Inv.costP_dec fun s2 _ h2 v1 hv1 _ => ?_
    subst h2
    have hgb1 : s1.globals.lookup (nm "bal_accounts") = some (.val (.word o.base)) :=
      Frames.gword_some h1.2
    have hld1 : v1 = .val (.word (MemSafe.rd s0.memory (o.base + BitVec.ofNat 64 24))) := by
      have hgv : ev (setVarHOLFinite (nm "items") v0 s1) (.var .global (nm "bal_accounts")) =
          some (.val (.word o.base)) := hgb1
      have h' := HtabEntries.ld_w (ev_add2 hgv (ev_cw _ 24)) hv1
      rw [h']
      change ValueHOL.val (.word (MemSafe.rd s1.memory _)) = _
      rw [h1.1.1]
    subst hld1
    refine Inv.costP_dec fun s3 _ h3 v2 hv2 _ => ?_
    subst h3
    rw [ev_cw] at hv2; cases hv2
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost tail_cost)
    unfold outerW
    refine (while_less_bounded_inv
      (J := fun t => SameMem s0 t ∧ gword t (nm "bal_accounts") = some o.base)
      (i := nm "i") (n := nm "cap")
      (N := MemSafe.rd s0.memory (o.base + BitVec.ofNat 64 24))
      (M := BuilderHeapCountFast.cap20) (B := obPriceGFast)
      hCapLe (by decide) (fun _ h => h)
      ((obBody_costP_fast hG ho hot).pre (fun _ _ ⟨⟨hSM, hba⟩, I, hI, _⟩ => ⟨hSM, hba, I, hI⟩))
      ?_ ob_steps hKeepCap).pre ?_
    · intro t ht ⟨hSMt, hbat⟩ hexit
      have hmt := mw_preserved ht_mwClosed obBody t ob_mw (by rw [ht.1]; exact guestCtx_code)
      have hgt := gw_preserved ht_gwClosed_ba obBody t ob_gw (by rw [ht.1]; exact guestCtx_code)
      exact ⟨⟨hmt.trans hSMt.1, (memaddrs_preserved t obBody).trans hSMt.2.1,
          (Inv.be_preserved t obBody).trans hSMt.2.2⟩,
        by unfold gword at hbat ⊢; change (match (t.evaluateHOLFiniteState obBody).2.globals.lookup baN with | some (.val (.word w)) => some w | _ => none) = _; rw [hgt]; exact hbat⟩
    · rintro t _ rfl
      refine ⟨⟨h1.1, h1.2⟩,
        (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact hP s0 hs0 ⟨⟨rfl, rfl, rfl⟩, hgb⟩ hg

#eval ("cVbalGFast", cVbalGFast)
#print axioms htab_has_cost_fast
#print axioms vbal_condCostG_fast

end InitECandidate.Solver.Tight2
