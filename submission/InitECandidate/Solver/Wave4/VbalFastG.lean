import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Eb.FastTailCost
import InitECandidate.Solver.MemSafe.Bal.ItemSpec
import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.Vbal.Fast

/-!
# Fast `htab_has` under `TableWF` and `validate_block_access_list_gas_limit` under `G` (`Wave4/VbalFastG.lean`)

1. `htab_has_cost_fast`: mirrors `Htab.htab_get_cost_fast` (`509` ticks vs `44.02B`, **86.5M× drop**).
2. `vbal_condCostG_fast`: under `Eb.FastTailCost.VbalPreG`, `bal_accounts : tHTd20` gives
   `cap ≤ cap20`; every live entry returns `ad : tAD` whose `sc = ad[0] : tHTl32` (`TableWF` with
   `klen = 32 ≤ 60`, so `htab_has` costs `bGetFast = 509`) and `sr = ad[1] : tHTh32` (`rcap ≤ cap32`),
   and `obBody` is memory-read-only (`Vbal.ob_mw`) and preserves `bal_accounts` (`Vbal.ob_gw`).
   Drops `cVbalG` from `~3.72 × 10^26` to **`~1.845 × 10^19`** (eliminating `~372 × 10^24`, 7.5% of `bVsnp`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.VbalFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.Htab
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal

variable {σ : Type}

/-! ## 1. `htab_has` under `FindPre` (`bGetFast = 509` ticks) -/

def hasBody : ProgHOL 64 :=
  .decCall (nm "leaf") .one (nm "htab_find_leaf") [lv (nm "t"), lv (nm "key")]
    (.seq (.ite (.cmp .equal (lv (nm "leaf")) (cw 0)) (.return (cw 0)) .skip)
      (.dec (nm "klen") .one (tLoad 0)
        (.dec (nm "stride") .one (tLoad 8)
          (.dec (nm "keys") .one (tLoad 32)
            (.decCall (nm "eq") .one (nm "memeq") [setKey, lv (nm "key"), lv (nm "klen")]
              (.return (lv (nm "eq"))))))))

theorem entry_htab_has : fnEntry Guest.Software.guestFn_htab_has =
    (nm "htab_has", getParams, hasBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem code_htab_has : guestCode (nm "htab_has") = some (getParams, hasBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
    entry_htab_has

abbrev bHasFast : Nat := bGetFast

theorem htab_has_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_has") FindPre bHasFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', hK'⟩ := lookupCode_two code_htab_has (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  let m0 := s0.memory
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) hasBody bHasFast from H s0 hs0 rfl hg0
  unfold hasBody bHasFast bGetFast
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
      rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw s1 0)] at hw; cases hw; rw [hm1', mem_word m0]; rfl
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

/-! ## 2. Bounded `<` counter loop with invariant `P` -/

private def cntMu (N : BitVec 64) (i : MlS) (u : State σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private theorem while_less_bounded_inv {P : State σ → Prop} {i n : MlS} {body : ProgHOL 64}
    {N : BitVec 64} {M B : Nat}
    (hN : N.toNat ≤ M) (hM : M < 2 ^ 63)
    (hDec : ∀ u, P u → P (decClockHOLFinite u))
    (hBody : Inv.CostP σ guestCtx (fun u => P u ∧ ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I))) body B)
    (hPres : ∀ u, InCtx u guestCtx → P u → CondTrue u (.cmp .less (lv i) (lv n)) →
      Tracked (evaluateHOLFiniteState u body).1 →
      ((evaluateHOLFiniteState u body).1 = none ∨ (evaluateHOLFiniteState u body).1 = some .continue) →
      P (evaluateHOLFiniteState u body).2)
    (hStep : Steps σ i (· + BitVec.ofNat 64 1) body)
    (hKeep : Keeps σ n body) :
    Inv.CostP σ guestCtx
      (fun u => P u ∧ u.locals.lookup n = some (.val (.word N)) ∧
        ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (.cmp .less (lv i) (lv n)) body) ((M + 1) * (B + 1)) := by
  refine Inv.costP_while
    (I := fun u => P u ∧ u.locals.lookup n = some (.val (.word N)) ∧
      ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
    (cntMu N i) M (fun u ⟨hP, h⟩ => ⟨hDec u hP, h⟩) (fun _ => rfl)
    (hBody.pre fun _ _ ⟨⟨hP, _, I, hi, _⟩, _⟩ => ⟨hP, I, hi⟩) ?_ ?_ ?_
  · intro u hu ⟨⟨hP, hn, I, hi, hIle⟩, hc⟩ htr hexit
    obtain ⟨w, hw, hw0⟩ := hc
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
    refine ⟨hPres u hu hP ⟨w, hw, hw0⟩ htr hexit, hn1.trans hn, I + BitVec.ofNat 64 1, hi1, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro u _ ⟨_, _, I, hi, _⟩ _
    simp only [cntMu, hi]; omega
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
    simp only [cntMu, hi] at hk
    simp only [cntMu, hi1]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

/-! ## 3. `validate_block_access_list_gas_limit` under `VbalPreG` -/

abbrev ibPriceG : Nat := 1 + 0 + (max (1 + bHasFast + 0) 0 + 0)
abbrev innerPriceG : Nat := (BuilderHeapCountFast.cap32 + 1) * (ibPriceG + 1)
abbrev obPriceG : Nat := 1 + 0 + (max (0 + innerPriceG) 0 + 0)
abbrev cVbalGFast : Nat :=
  (BuilderHeapCountFast.cap20 + 1) * (obPriceG + 1) + 18446744073709551620

private theorem ib_keeps_sc : Keeps σ (nm "sc") Vbal.ibBody :=
  keepsB_sound (nm "sc") Vbal.ibBody (by decide_cbv)

private theorem ib_steps_j : Steps σ (nm "j") (· + BitVec.ofNat 64 1) Vbal.ibBody := by
  have h := stepsB_sound (σ := σ) (nm "j") true Vbal.ibBody Vbal.ib_steps
  simpa [stepFun] using h

private theorem ib_keeps_rcap' : Keeps σ (nm "rcap") Vbal.ibBody :=
  keepsB_sound (nm "rcap") Vbal.ibBody Vbal.ib_keeps_rcap

private theorem ibBody_costG {s0 : State σ} {SC : BitVec 64}
    (hwf : TableWF s0 SC) (hkl : (hdr s0.memory SC 0).toNat ≤ 60) :
    Inv.CostP σ guestCtx
      (fun t => t.memory = s0.memory ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
        t.locals.lookup (nm "sc") = some (.val (.word SC)))
      Vbal.ibBody ibPriceG := by
  unfold Vbal.ibBody ibPriceG
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost Vbal.item_cost) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (funSpec_item_j guestCtx_code) (Frames.funSpec_dom _)) ?_
  intro s _ ⟨hm, hma, hbe, hsc⟩ _ _ _ v st ⟨⟨hm1, _, hd1, hbe1, _⟩, _⟩ _ hsh
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
  match ws, hws with
  | [a, b, c], _ =>
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Band.costP_decCall (htab_has_cost_fast (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro u _ ⟨rfl, -⟩ vs1 hvs1 cal1
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs1
    have hsc1 : (setVarHOLFinite (nm "e") (wv [a, b, c]) { st with locals := s.locals }).locals.lookup (nm "sc") =
        some (.val (.word SC)) := (lk_set_ne _ _ (by decide)).trans hsc
    change ev (setVarHOLFinite (nm "e") (wv [a, b, c]) { st with locals := s.locals }) (lv (nm "sc")) = _ at ha
    rw [ev_lv, hsc1] at ha; cases ha
    have he1 : ev (setVarHOLFinite (nm "e") (wv [a, b, c]) { st with locals := s.locals })
        (.rfield 1 (lv (nm "e"))) = some (.val (.word b)) := by
      have hlk : (setVarHOLFinite (nm "e") (wv [a, b, c]) { st with locals := s.locals }).locals.lookup (nm "e") =
          some (wv [a, b, c]) := lk_set_self _ _ _
      exact ev_rfield (Struct.ev_lw' hlk) 1
    change ev (setVarHOLFinite (nm "e") (wv [a, b, c]) { st with locals := s.locals })
      (.rfield 1 (lv (nm "e"))) = _ at hb
    rw [he1] at hb; cases hb
    refine ⟨SC, b, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite _ cal1) SC
      (hm1.trans hm) (hd1.trans hma) (hbe1.trans hbe) hwf, ?_⟩
    change (hdr st.memory SC 0).toNat ≤ 60
    rw [hm1]; change (hdr s.memory SC 0).toNat ≤ 60; rw [hm]; exact hkl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip)

private theorem innerS_costG {s0 : State σ} {SC SR : BitVec 64}
    (hwf : TableWF s0 SC) (hkl : (hdr s0.memory SC 0).toNat ≤ 60)
    (hSRcap : (MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap32) :
    Inv.CostP σ guestCtx
      (fun t => t.memory = s0.memory ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
        t.locals.lookup (nm "sc") = some (.val (.word SC)) ∧
        t.locals.lookup (nm "sr") = some (.val (.word SR)))
      Vbal.innerS innerPriceG := by
  rw [Vbal.innerS_shape]
  refine Inv.costP_dec fun s _ ⟨hm, hma, hbe, hsc, hsr⟩ v hv _ => ?_
  have hv_eq : v = .val (.word (MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24))) := by
    have h1 := HtabEntries.ld_w (ev_add2 (by change ev s (lv (nm "sr")) = _; rw [ev_lv]; exact hsr) (ev_cw _ 24)) hv
    rw [h1]; change ValueHOL.val (.word (MemSafe.rd s.memory _)) = _; rw [hm]
  subst hv_eq
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  rw [ev_cw] at hv1; cases hv1
  refine (while_less_bounded_inv
    (P := fun t => t.memory = s0.memory ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
      t.locals.lookup (nm "sc") = some (.val (.word SC)))
    (i := nm "j") (n := nm "rcap") (N := MemSafe.rd s0.memory (SR + BitVec.ofNat 64 24))
    (M := BuilderHeapCountFast.cap32) (B := ibPriceG)
    hSRcap (by decide) (fun _ h => h) ((ibBody_costG hwf hkl).pre fun _ _ h => h.1) ?_ ib_steps_j ib_keeps_rcap').pre ?_
  · intro u hu ⟨hm', hma', hbe', hsc'⟩ _ _ hexit
    have hmem := mw_preserved Vbal.ht_mwClosed Vbal.ibBody u Vbal.ib_mw (by rw [hu.1]; exact guestCtx_code)
    have hd := memaddrs_preserved u Vbal.ibBody
    have hbe_e := Spec.Inv.be_preserved u Vbal.ibBody
    have hsc1 := ib_keeps_sc u (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨hmem.trans hm', hd.trans hma', hbe_e.trans hbe', hsc1.trans hsc'⟩
  · rintro t _ rfl
    refine ⟨⟨hm, hma, hbe, (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hsc)⟩,
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

private theorem obBody_costG {Γ : Gam} {s0 : State σ} {o : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (ho : o ∈ Γ) (hot : o.ty = tHTd20) :
    Inv.CostP σ guestCtx
      (fun t => t.memory = s0.memory ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
        t.globals.lookup Vbal.baN = some (.val (.word o.base)) ∧
        ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)))
      Vbal.obBody obPriceG := by
  have hG0 := hG
  obtain ⟨p0, hp0, hord0, hL0, hFl0, -, -, hW0⟩ := hG0
  have hko0 : hkOf o.ty = .tab := by rw [hot]; decide
  have hw0 : tabW Γ s0 o := htabHooks_guestR.get Γ s0 o hko0 (hW0 o ho)
  unfold Vbal.obBody obPriceG
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost Vbal.item_cost) (fun _ _ _ _ _ _ => trivial)
    (funSpec_item_j guestCtx_code) ?_
  intro s _ ⟨hm, hma, hbe, hba, I, hIi⟩ vs hvs callee v st ⟨hm1, _, hd1, hbe1, hret⟩ _ hsh
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
  match ws, hws with
  | [a, b, c], _ =>
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  -- Active branch: `a ≠ 0`, extract `ad : tAD`, `sc : tHTl32`, `sr : tHTh32`!
  refine Inv.CostP.pre (P := fun t => t = setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals } ∧
      a ≠ 0) ?_ ?_
  swap
  · rintro t _ ⟨rfl, w, hw, hw0'⟩
    refine ⟨rfl, ?_⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0'
    have hs0 : ev (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals })
        (.rfield 0 (lv (nm "s"))) = some (.val (.word a)) := by
      have hlk : (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }).locals.lookup (nm "s") =
          some (wv [a, b, c]) := lk_set_self _ _ _
      exact ev_rfield (Struct.ev_lw' hlk) 0
    change ev (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals })
      (.rfield 0 (lv (nm "s"))) = _ at hx
    rw [hs0] at hx; rw [ev_cw] at hy; cases hx; cases hy
    intro ha0; subst ha0
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  -- Now extract `o_ad ∈ Γ` from `hret` + `hw0`
  intro t ht ⟨hteq, ha0⟩ hg
  subst hteq
  obtain ⟨v1, v2, rfl, hv1, hv2⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs
  change s.globals.lookup Vbal.baN = _ at hv1
  rw [hba] at hv1; cases hv1
  change s.locals.lookup (nm "i") = _ at hv2
  rw [hIi] at hv2; cases hv2
  obtain ⟨hI, -, hc⟩ := hret _ rfl o.base I rfl a b c rfl ha0
  have hcmem : (callEntryStateHOLFinite s callee).memory = s0.memory := hm
  rw [hcmem] at hI hc
  have hfit_ad : Fits Γ (valK o.ty) c := hw0.2.2.2.2.1 c ⟨I, hI, hc.symm⟩
  have hvk : valK o.ty = .ptr tAD := by rw [hot]; decide
  rw [hvk] at hfit_ad
  obtain ⟨o_ad, ho_ad, hoad_b, hoad_t⟩ := hfit_ad
  -- Extract `sc = ad[0] : tHTl32` and `sr = ad[1] : tHTh32`
  have had_sz : 40 ≤ o_ad.size := by
    have := (hL0.1 o_ad ho_ad).2.2.2.1
    rw [hoad_t] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit_sc := hFl0 o_ad ho_ad 0 (by unfold Obj.HasSlot; omega)
  rw [hoad_t, show (guestC.ty tAD) = adTy from rfl, show adTy.slot 0 = .ptr tHTl32 from by decide] at hfit_sc
  obtain ⟨o_sc, ho_sc, hosc_b, hosc_t⟩ := hfit_sc
  have hfit_sr := hFl0 o_ad ho_ad 1 (by unfold Obj.HasSlot; omega)
  rw [hoad_t, show (guestC.ty tAD) = adTy from rfl, show adTy.slot 1 = .ptr tHTh32 from by decide] at hfit_sr
  obtain ⟨o_sr, ho_sr, hosr_b, hosr_t⟩ := hfit_sr
  have hsc_rd : MemSafe.rd s0.memory (c + BitVec.ofNat 64 0) = o_sc.base := by
    have hcell : o_ad.cell 0 = c + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hoad_b]
    rw [← hcell]; exact hosc_b.symm
  have hsr_rd : MemSafe.rd s0.memory (c + BitVec.ofNat 64 8) = o_sr.base := by
    have hcell : o_ad.cell 1 = c + BitVec.ofNat 64 8 := by unfold Obj.cell; rw [hoad_b]
    rw [← hcell]; exact hosr_b.symm
  have hsc_tw : tabW Γ s0 o_sc := htabHooks_guestR.get Γ s0 o_sc (by rw [hosc_t]; decide) (hW0 o_sc ho_sc)
  have hsc_kl : (hdr s0.memory o_sc.base 0).toNat ≤ 60 := by
    rw [hsc_tw.2.2.2.2.2, hosc_t]; decide
  have hsr_cap : (MemSafe.rd s0.memory (o_sr.base + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap32 :=
    BuilderHeapCountFast.g_table_count_heap32 htabHooks_guestR hG ho_sr
      (by rw [hosr_t]; decide) (by rw [hosr_t]; rfl) (by rw [hosr_t]; decide)
  -- Walk the three `dec`s (`ad`, `sc`, `sr`), `items = ...`, `innerS`
  have hwalk : Inv.CostP σ guestCtx
      (fun u => u = setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals })
      (.dec (nm "ad") .one (.rfield 2 (lv (nm "s")))
        (.dec (nm "sc") .one (.load .one (.op .add [lv (nm "ad"), cw 0]))
          (.dec (nm "sr") .one (.load .one (.op .add [lv (nm "ad"), cw 8]))
            (.seq (.assign VarKind.local (nm "items") (.op .add [lv (nm "items"), cw 1, .load .one (.op .add [lv (nm "sc"), cw 24])]))
              Vbal.innerS))))
      (0 + innerPriceG) := by
    refine Inv.costP_dec fun u0 _ hu0 vad hvad _ => ?_
    subst hu0
    have hrf2 : ev (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals })
        (.rfield 2 (lv (nm "s"))) = some (.val (.word c)) := by
      have hlk : (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }).locals.lookup (nm "s") =
          some (wv [a, b, c]) := lk_set_self _ _ _
      exact ev_rfield (Struct.ev_lw' hlk) 2
    rw [hrf2] at hvad; cases hvad
    refine Inv.costP_dec fun u1 _ hu1 vsc hvsc _ => ?_
    subst hu1
    have hvsc_eq : vsc = .val (.word o_sc.base) := by
      have h1 := HtabEntries.ld_w (ev_add2 (by rw [ev_lv]; exact lk_set_self _ _ _) (ev_cw _ 0)) hvsc
      rw [h1]; change ValueHOL.val (.word (MemSafe.rd st.memory _)) = _; rw [hm1]; change ValueHOL.val (.word (MemSafe.rd s.memory _)) = _; rw [hm, hsc_rd]
    subst hvsc_eq
    refine Inv.costP_dec fun u2 _ hu2 vsr hvsr _ => ?_
    subst hu2
    have hvsr_eq : vsr = .val (.word o_sr.base) := by
      have had2 : (setVarHOLFinite (nm "sc") (.val (.word o_sc.base))
          (setVarHOLFinite (nm "ad") (.val (.word c))
            (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }))).locals.lookup (nm "ad") =
          some (.val (.word c)) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have h1 := HtabEntries.ld_w (ev_add2 (by rw [ev_lv]; exact had2) (ev_cw _ 8)) hvsr
      rw [h1]; change ValueHOL.val (.word (MemSafe.rd st.memory _)) = _; rw [hm1]; change ValueHOL.val (.word (MemSafe.rd s.memory _)) = _; rw [hm, hsr_rd]
    subst hvsr_eq
    refine Inv.costP_seq (R := fun u => u.memory = s0.memory ∧ u.memaddrs = s0.memaddrs ∧ u.be = s0.be ∧
        u.locals.lookup (nm "sc") = some (.val (.word o_sc.base)) ∧
        u.locals.lookup (nm "sr") = some (.val (.word o_sr.base)))
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (innerS_costG hsc_tw.2.2.1 hsc_kl hsr_cap)
    refine hoare_assign fun u3 _ hu3 _ _ _ _ => ?_
    subst hu3
    refine ⟨hm1.trans hm, hd1.trans hma, hbe1.trans hbe,
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)⟩
  exact hwalk _ ht rfl hg

/-- **`validate_block_access_list_gas_limit` under `VbalPreG`**: `cVbalGFast ≈ 1.845 × 10^19`
(down from `~3.72 × 10^26`, saving `~372 × 10^24`). -/
theorem vbal_condCostG_fast :
    Inv.CalleeCostP σ guestCtx (nm "validate_block_access_list_gas_limit")
      Eb.FastTailCost.VbalPreG cVbalGFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one Vbal.code_vb hl
  unfold Vbal.vbBody cVbalGFast
  intro s hs ⟨_, Γ, hG, o, ho, hot, hgb⟩ hg
  have hCapLe : (MemSafe.rd s.memory (o.base + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap20 :=
    BuilderHeapCountFast.g_table_count_heap20 htabHooks_guestR hG ho
      (by rw [hot]; decide) (by rw [hot]; rfl) (by rw [hot]; decide)
  have hKeepCap : Keeps σ (nm "cap") Vbal.obBody :=
    keepsB_sound (nm "cap") Vbal.obBody (by decide_cbv)
  have hP : Inv.CostP σ guestCtx
      (fun t => t.memory = s.memory ∧ t.memaddrs = s.memaddrs ∧ t.be = s.be ∧
        t.globals.lookup Vbal.baN = some (.val (.word o.base)))
      (.dec (nm "items") .one (cw 0)
        (.dec (nm "cap") .one (.load .one (.op .add [.var .global (nm "bal_accounts"), cw 24]))
          (.dec (nm "i") .one (cw 0)
            (.seq Vbal.outerW Vbal.tailS))))
      ((BuilderHeapCountFast.cap20 + 1) * (obPriceG + 1) + 18446744073709551620) := by
    refine Inv.costP_dec fun s0 _ h0 v0 _ _ => ?_
    refine Inv.costP_dec fun s1 _ h1 v1 hv1 _ => ?_
    subst h1
    have hld1 : v1 = .val (.word (MemSafe.rd s.memory (o.base + BitVec.ofNat 64 24))) := by
      have hgv : ev (setVarHOLFinite (nm "items") v0 s0) (.var .global (nm "bal_accounts")) =
          some (.val (.word o.base)) := h0.2.2.2
      have h' := HtabEntries.ld_w (ev_add2 hgv (ev_cw _ 24)) hv1
      rw [h']; change ValueHOL.val (.word (MemSafe.rd s0.memory _)) = _; rw [h0.1]
    subst hld1
    refine Inv.costP_dec fun s2 _ h2 v2 hv2 _ => ?_
    subst h2
    rw [ev_cw] at hv2; cases hv2
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost Vbal.tail_cost)
    refine (while_less_bounded_inv
      (P := fun t => t.memory = s.memory ∧ t.memaddrs = s.memaddrs ∧ t.be = s.be ∧
        t.globals.lookup Vbal.baN = some (.val (.word o.base)))
      (i := nm "i") (n := nm "cap") (N := MemSafe.rd s.memory (o.base + BitVec.ofNat 64 24))
      (M := BuilderHeapCountFast.cap20) (B := obPriceG)
      hCapLe (by decide) (fun _ h => h) ((obBody_costG hG ho hot).pre fun _ _ ⟨⟨h1, h2, h3, h4⟩, h5⟩ => ⟨h1, h2, h3, h4, h5⟩) ?_ Vbal.ob_steps hKeepCap).pre ?_
    · intro u hu ⟨hm', hma', hbe', hba'⟩ _ _ _
      have hmem := mw_preserved Vbal.ht_mwClosed Vbal.obBody u Vbal.ob_mw (by rw [hu.1]; exact guestCtx_code)
      have hglb := gw_preserved Vbal.ht_gwClosed_ba Vbal.obBody u Vbal.ob_gw (by rw [hu.1]; exact guestCtx_code)
      have hd := memaddrs_preserved u Vbal.obBody
      have hbe_e := Spec.Inv.be_preserved u Vbal.obBody
      exact ⟨hmem.trans hm', hd.trans hma', hbe_e.trans hbe', hglb.trans hba'⟩
    · rintro t _ rfl
      refine ⟨h0, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact hP s hs ⟨rfl, rfl, rfl, Frames.gword_some hgb⟩ hg

#eval ("bHasFast", bHasFast)
#eval ("cVbalGFast", cVbalGFast)
#print axioms htab_has_cost_fast
#print axioms vbal_condCostG_fast

end InitECandidate.Solver.Wave4.VbalFastG
