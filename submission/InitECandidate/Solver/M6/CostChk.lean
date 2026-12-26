import InitECandidate.Solver.Dst.Kit
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Band3.WsShortFastG

/-!
# Generic `chk`-guided G-aware cost checker (`M6/CostChk.lean`)

Automatically prices any loop-free `MemSafe.chk`-verified function under `G`:
- `htab_get(T, K)` / `htab_del(T, K)` with `T : .fk (.ptr t)` or `.gp t 0` (`hkOf t = .tab`)
  → `Htab.bGetFast` / `Htab.bDelFast` (`509` ticks vs `44.02B`!)
- `htab_set(T, K, V)` with `T : .fk (.ptr t)` or `.gp t 0` (`hkOf t = .tab`)
  → `Htab.bSetFast` (`23.59M` ticks vs `180.39B`!)
- Any callee in `T.w` (`CalleeCostP ... WsGPre`, e.g. `ws_get_account_optional`, `ws_storage_root_of`)
  → `64.90B` vs `5.21T`!
- Any callee in `T.c` (`CondCost ... guestC guestHooksR ... ReqOK cs`)
  → dispatches via `Dst.pre_at_call`!
- Any callee in `T.u` (`CalleeCost`) → unconditional cost!

Every single function in the account/code/warm/clear/opcode layer then verifies in one `decide_cbv`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Dst
open InitECandidate.Solver.Band3.WsShortFastG

variable {σ : Type}

/-- Abstract value guaranteed to be a non-null hash-table header (`Hooks.hkOf t = .tab`). -/
def isTabAV : AV → Bool
  | .fk (.ptr t) => Hooks.hkOf t == .tab
  | .gp t 0 => Hooks.hkOf t == .tab
  | _ => false

theorem isTabAV_sound {Γ : Gam} {Θ : List (BitVec 64 × Nat)} {av : AV} {v : ValueHOL 64}
    (ht : isTabAV av = true) (hv : VOk Γ Θ av v) :
    ∃ T o, v = .val (.word T) ∧ o ∈ Γ ∧ o.base = T ∧ Hooks.hkOf o.ty = .tab := by
  cases av with
  | fk k =>
    cases k with
    | ptr t =>
      simp only [isTabAV, beq_iff_eq] at ht
      obtain ⟨w, rfl, o, ho, hob, hot⟩ := hv
      exact ⟨w, o, rfl, ho, hob, hot.symm ▸ ht⟩
    | _ => simp [isTabAV] at ht
  | gp t o0 =>
    cases o0 with
    | zero =>
      simp only [isTabAV, beq_iff_eq] at ht
      obtain ⟨w, rfl, ob, hob, hot, hw⟩ := hv
      have hw' : w = ob.base := by simpa using hw
      exact ⟨w, ob, rfl, hob, hw'.symm, hot.symm ▸ ht⟩
    | succ _ => simp [isTabAV] at ht
  | _ => simp [isTabAV] at ht

theorem isWord_sound {Γ : Gam} {Θ : List (BitVec 64 × Nat)} {av : AV} {v : ValueHOL 64}
    (hw : av.isWord = true) (hv : VOk Γ Θ av v) : ∃ w, v = .val (.word w) := by
  cases av with
  | unk => simp [AV.isWord] at hw
  | wide _ => simp [AV.isWord] at hw
  | top | cst _ | gp _ _ | fk _ | tmp _ _ | np _ _ =>
    obtain ⟨w, rfl, -⟩ := hv
    exact ⟨w, rfl⟩

/-- Price tables for `costChk`. -/
structure CPriceTbl where
  u : List (MlS × Nat) := []
  w : List (MlS × Nat) := []
  c : List (MlS × Sig × List Cap × Nat) := []

/-- Soundness of a `CPriceTbl` for `guestCtx` under `guestC` / `guestHooksR`. -/
structure CPriceTblSound (σ : Type) (T : CPriceTbl) : Prop where
  hu : ∀ f B, (f, B) ∈ T.u → CalleeCost σ guestCtx f B
  hw : ∀ f B, (f, B) ∈ T.w → Inv.CalleeCostP σ guestCtx f WsGPre B
  hc : ∀ f sg cs B, (f, sg, cs, B) ∈ T.c →
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg (fun _ s Γ => ReqOK cs s Γ) B

theorem lookup_mem_of_eq {α β : Type} [BEq α] [LawfulBEq α] {l : List (α × β)} {k : α} {v : β}
    (h : l.lookup k = some v) : (k, v) ∈ l := by
  induction l with
  | nil => simp at h
  | cons hd tl ih =>
    simp only [List.lookup] at h
    split at h
    · rename_i he
      cases h
      have := beq_iff_eq.mp he
      subst this
      exact List.mem_cons_self ..
    · exact List.mem_cons_of_mem _ (ih h)

private def decEqSig (a b : Sig) : Decidable (a = b) :=
  match a, b with
  | ⟨p1, r1, g1, gr1⟩, ⟨p2, r2, g2, gr2⟩ =>
    if h1 : p1 = p2 then
      if h2 : r1 = r2 then
        if h3 : g1 = g2 then
          if h4 : gr1 = gr2 then
            isTrue (by subst h1 h2 h3 h4; rfl)
          else isFalse (by intro h; cases h; exact h4 rfl)
        else isFalse (by intro h; cases h; exact h3 rfl)
      else isFalse (by intro h; cases h; exact h2 rfl)
    else isFalse (by intro h; cases h; exact h1 rfl)

scoped instance : DecidableEq Sig := decEqSig
scoped instance : BEq Sig := instBEqOfDecidableEq
scoped instance : BEq Cap := instBEqOfDecidableEq

/-- Look up a call's cost at abstract environment `A`. -/
def priceCall (E : CEnv) (T : CPriceTbl) (A : AEnv) (f : MlS) (args : List (ExpHOL 64)) : Option Nat :=
  let avs := args.map (aev E.C A chkFuel)
  if f == nm "htab_get" && avs.length == 2 && isTabAV (avs.getD 0 .unk) && (avs.getD 1 .unk).isWord then
    some Htab.bGetFast
  else if f == nm "htab_has" && avs.length == 2 && isTabAV (avs.getD 0 .unk) && (avs.getD 1 .unk).isWord then
    some Htab.bGetFast
  else if f == nm "htab_del" && avs.length == 2 && isTabAV (avs.getD 0 .unk) && (avs.getD 1 .unk).isWord then
    some Htab.bDelFast
  else if f == nm "htab_set" && avs.length == 3 && isTabAV (avs.getD 0 .unk) &&
      (avs.getD 1 .unk).isWord && (avs.getD 2 .unk).isWord then
    some Htab.bSetFast
  else
    match T.w.lookup f with
    | some B => some B
    | none =>
      match findEnt E A f avs with
      | some (_, sg, cs) =>
        match T.c.find? (fun e => e.1 == f && e.2.1 == sg && e.2.2.1 == cs) with
        | some (_, _, _, B) => some B
        | none => T.u.lookup f
      | none => T.u.lookup f

private def hasBodyC : ProgHOL 64 :=
  .decCall (nm "leaf") .one (nm "htab_find_leaf") [lv (nm "t"), lv (nm "key")]
    (.seq (.ite (.cmp .equal (lv (nm "leaf")) (cw 0)) (.return (cw 0)) .skip)
      (.dec (nm "klen") .one (.load .one (.op .add [lv (nm "t"), cw 0]))
        (.dec (nm "stride") .one (.load .one (.op .add [lv (nm "t"), cw 8]))
          (.dec (nm "keys") .one (.load .one (.op .add [lv (nm "t"), cw 32]))
            (.decCall (nm "eq") .one (nm "memeq")
              [.op .add [lv (nm "keys"), .panop .mul [lv (nm "leaf"), lv (nm "stride")]],
               lv (nm "key"), lv (nm "klen")]
              (.return (lv (nm "eq"))))))))

private def hasParamsC : List (MlS × ShapeHOL) := [(nm "t", .one), (nm "key", .one)]

private theorem entry_htab_hasC : fnEntry Guest.Software.guestFn_htab_has =
    (nm "htab_has", hasParamsC, hasBodyC, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem code_htab_hasC : guestCode (nm "htab_has") = some (hasParamsC, hasBodyC, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
    entry_htab_hasC

private theorem htab_has_cost_fastC : Inv.CalleeCostP σ guestCtx (nm "htab_has") Htab.FindPre Htab.bGetFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', hK'⟩ := lookupCode_two code_htab_hasC (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  let m0 := s0.memory
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) hasBodyC Htab.bGetFast from H s0 hs0 rfl hg0
  unfold hasBodyC Htab.bGetFast
  refine Band.costP_decCall (Htab.find_leaf_cost_fast (σ := σ)) ?_ (Inv.funSpec_find_leaf_mw guestCtx_code) ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hT0) (evs_cons (by rw [ev_lv]; exact hK0) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, Inv.tableWF_memOnly s0 (callEntryStateHOLFinite s0 cal1) T rfl rfl rfl hwf, hkl⟩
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
    have hvk_eq : vk = .val (.word (Inv.hdr m0 T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
      rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw s1 0)] at hw; cases hw
      rw [hm1']; unfold Inv.hdr Inv.rd; cases m0 (T + BitVec.ofNat 64 0); rfl
    subst hvk_eq
    refine Inv.costP_dec fun s2 _ h2 vstr _ _ => ?_
    subst s2
    refine Inv.costP_dec fun s3 _ h3 vkeys _ _ => ?_
    subst s3
    refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 60) (by decide)) ?_ (funSpec_true _) ?_
    · rintro t _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hkl_lk : (setVarHOLFinite (nm "keys") vkeys (setVarHOLFinite (nm "stride") vstr
          (setVarHOLFinite (nm "klen") (.val (.word (Inv.hdr m0 T 0))) s1))).locals.lookup (nm "klen") =
          some (.val (.word (Inv.hdr m0 T 0))) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
      rw [ev_lv, hkl_lk] at ha3; cases ha3
      exact ⟨Inv.hdr m0 T 0, rfl, hkl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_return _)

private theorem priceCall_sound {a : Act σ} (ha : ActOK a guestCtx)
    {E : CEnv} (hE : E.C = a.C) (hcE : E.caps = a.caps)
    (hCb : a.Cb = guestC) (hHa : a.H = Hooks.guestHooksR (σ := σ))
    {T : CPriceTbl} (hPT : CPriceTblSound σ T)
    {A : AEnv} {f : MlS} {args : List (ExpHOL 64)} {B : Nat}
    (hp : priceCall E T A f args = some B) :
    ∃ (Pre : List (ValueHOL 64) → State σ → Prop),
      Inv.CalleeCostP σ guestCtx f Pre B ∧
      ∀ Γ Θ s, InCtx s guestCtx → IG a A Γ Θ s →
        ∀ vs, evs s args = some vs → ∀ callee, Pre vs (callEntryStateHOLFinite s callee) := by
  unfold priceCall at hp
  dsimp only at hp
  by_cases h1 : (f == nm "htab_get" && (args.map (aev E.C A chkFuel)).length == 2 &&
      isTabAV ((args.map (aev E.C A chkFuel)).getD 0 .unk) &&
      ((args.map (aev E.C A chkFuel)).getD 1 .unk).isWord) = true
  · rw [if_pos h1] at hp
    simp only [Option.some.injEq] at hp; subst hp
    simp only [Bool.and_eq_true, beq_iff_eq, List.length_map] at h1
    obtain ⟨⟨⟨rfl, hlen⟩, htab⟩, hw1⟩ := h1
    refine ⟨Htab.FindPre, Htab.htab_get_cost_fast, ?_⟩
    intro Γ Θ s hs hig vs hvs callee
    obtain ⟨p, hh, ht, hl⟩ := hig
    obtain ⟨hvlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) args vs hvs
    have hvs2 : vs.length = 2 := hvlen.trans hlen
    match args, vs, hlen, hvs2, hvs, htab, hw1, hvok with
    | [e0, e1], [v0, v1], _, _, hvs, htab, hw1, hvok =>
      have hv0 : VOk Γ Θ (aev E.C A chkFuel e0) v0 := by simpa [hE] using hvok 0 (by simp)
      have hv1 : VOk Γ Θ (aev E.C A chkFuel e1) v1 := by simpa [hE] using hvok 1 (by simp)
      obtain ⟨T0, o, rfl, ho, hob, hko⟩ := isTabAV_sound (by simpa using htab) hv0
      obtain ⟨K0, rfl⟩ := isWord_sound (by simpa using hw1) hv1
      have hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
        have hg0 := G_of_ig ha ⟨p, hh, ht, hl⟩
        rw [hCb, hHa] at hg0
        exact Struct.G_congr (s := s) (Rec.foldOK_guestR.hH) rfl rfl rfl rfl hg0
      exact Htab.findPre_of_G Hooks.htabHooks_guestR hG ho hob hko
  · rw [if_neg h1] at hp
    by_cases h1h : (f == nm "htab_has" && (args.map (aev E.C A chkFuel)).length == 2 &&
        isTabAV ((args.map (aev E.C A chkFuel)).getD 0 .unk) &&
        ((args.map (aev E.C A chkFuel)).getD 1 .unk).isWord) = true
    · rw [if_pos h1h] at hp
      simp only [Option.some.injEq] at hp; subst hp
      simp only [Bool.and_eq_true, beq_iff_eq, List.length_map] at h1h
      obtain ⟨⟨⟨rfl, hlen⟩, htab⟩, hw1⟩ := h1h
      refine ⟨Htab.FindPre, htab_has_cost_fastC, ?_⟩
      intro Γ Θ s hs hig vs hvs callee
      obtain ⟨p, hh, ht, hl⟩ := hig
      obtain ⟨hvlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) args vs hvs
      have hvs2 : vs.length = 2 := hvlen.trans hlen
      match args, vs, hlen, hvs2, hvs, htab, hw1, hvok with
      | [e0, e1], [v0, v1], _, _, hvs, htab, hw1, hvok =>
        have hv0 : VOk Γ Θ (aev E.C A chkFuel e0) v0 := by simpa [hE] using hvok 0 (by simp)
        have hv1 : VOk Γ Θ (aev E.C A chkFuel e1) v1 := by simpa [hE] using hvok 1 (by simp)
        obtain ⟨T0, o, rfl, ho, hob, hko⟩ := isTabAV_sound (by simpa using htab) hv0
        obtain ⟨K0, rfl⟩ := isWord_sound (by simpa using hw1) hv1
        have hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
          have hg0 := G_of_ig ha ⟨p, hh, ht, hl⟩
          rw [hCb, hHa] at hg0
          exact Struct.G_congr (s := s) (Rec.foldOK_guestR.hH) rfl rfl rfl rfl hg0
        exact Htab.findPre_of_G Hooks.htabHooks_guestR hG ho hob hko
    · rw [if_neg h1h] at hp
      by_cases h2 : (f == nm "htab_del" && (args.map (aev E.C A chkFuel)).length == 2 &&
          isTabAV ((args.map (aev E.C A chkFuel)).getD 0 .unk) &&
          ((args.map (aev E.C A chkFuel)).getD 1 .unk).isWord) = true
      · rw [if_pos h2] at hp
        simp only [Option.some.injEq] at hp; subst hp
        simp only [Bool.and_eq_true, beq_iff_eq, List.length_map] at h2
        obtain ⟨⟨⟨rfl, hlen⟩, htab⟩, hw1⟩ := h2
        refine ⟨Htab.FindPre, Htab.htab_del_cost_fast, ?_⟩
        intro Γ Θ s hs hig vs hvs callee
        obtain ⟨p, hh, ht, hl⟩ := hig
        obtain ⟨hvlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) args vs hvs
        have hvs2 : vs.length = 2 := hvlen.trans hlen
        match args, vs, hlen, hvs2, hvs, htab, hw1, hvok with
        | [e0, e1], [v0, v1], _, _, hvs, htab, hw1, hvok =>
          have hv0 : VOk Γ Θ (aev E.C A chkFuel e0) v0 := by simpa [hE] using hvok 0 (by simp)
          have hv1 : VOk Γ Θ (aev E.C A chkFuel e1) v1 := by simpa [hE] using hvok 1 (by simp)
          obtain ⟨T0, o, rfl, ho, hob, hko⟩ := isTabAV_sound (by simpa using htab) hv0
          obtain ⟨K0, rfl⟩ := isWord_sound (by simpa using hw1) hv1
          have hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
            have hg0 := G_of_ig ha ⟨p, hh, ht, hl⟩
            rw [hCb, hHa] at hg0
            exact Struct.G_congr (s := s) (Rec.foldOK_guestR.hH) rfl rfl rfl rfl hg0
          exact Htab.findPre_of_G Hooks.htabHooks_guestR hG ho hob hko
      · rw [if_neg h2] at hp
        by_cases h3 : (f == nm "htab_set" && (args.map (aev E.C A chkFuel)).length == 3 &&
            isTabAV ((args.map (aev E.C A chkFuel)).getD 0 .unk) &&
            ((args.map (aev E.C A chkFuel)).getD 1 .unk).isWord &&
            ((args.map (aev E.C A chkFuel)).getD 2 .unk).isWord) = true
        · rw [if_pos h3] at hp
          simp only [Option.some.injEq] at hp; subst hp
          simp only [Bool.and_eq_true, beq_iff_eq, List.length_map] at h3
          obtain ⟨⟨⟨⟨rfl, hlen⟩, htab⟩, hw1⟩, hw2⟩ := h3
          refine ⟨Htab.NewLeafPre, Htab.htab_set_cost_fast, ?_⟩
          intro Γ Θ s hs hig vs hvs callee
          obtain ⟨p, hh, ht, hl⟩ := hig
          obtain ⟨hvlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) args vs hvs
          have hvs3 : vs.length = 3 := hvlen.trans hlen
          match args, vs, hlen, hvs3, hvs, htab, hw1, hw2, hvok with
          | [e0, e1, e2], [v0, v1, v2], _, _, hvs, htab, hw1, hw2, hvok =>
            have hv0 : VOk Γ Θ (aev E.C A chkFuel e0) v0 := by simpa [hE] using hvok 0 (by simp)
            have hv1 : VOk Γ Θ (aev E.C A chkFuel e1) v1 := by simpa [hE] using hvok 1 (by simp)
            have hv2 : VOk Γ Θ (aev E.C A chkFuel e2) v2 := by simpa [hE] using hvok 2 (by simp)
            obtain ⟨T0, o, rfl, ho, hob, hko⟩ := isTabAV_sound (by simpa using htab) hv0
            obtain ⟨K0, rfl⟩ := isWord_sound (by simpa using hw1) hv1
            obtain ⟨V0, rfl⟩ := isWord_sound (by simpa using hw2) hv2
            have hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
              have hg0 := G_of_ig ha ⟨p, hh, ht, hl⟩
              rw [hCb, hHa] at hg0
              exact Struct.G_congr (s := s) (Rec.foldOK_guestR.hH) rfl rfl rfl rfl hg0
            exact Htab.newLeafPre_of_G Hooks.htabHooks_guestR hG ho hob hko
        · rw [if_neg h3] at hp
          cases hlw : T.w.lookup f with
          | some Bw =>
            rw [hlw] at hp; simp only [Option.some.injEq] at hp; subst hp
            refine ⟨WsGPre, hPT.hw f Bw (lookup_mem_of_eq hlw), ?_⟩
            intro Γ Θ s hs hig vs hvs callee
            obtain ⟨p, hh, ht, hl⟩ := hig
            have hg0 := G_of_ig ha ⟨p, hh, ht, hl⟩
            rw [hCb, hHa] at hg0
            exact ⟨Γ, p, Struct.G_congr (s := s) (Rec.foldOK_guestR.hH) rfl rfl rfl rfl hg0,
              hh.2.1⟩
          | none =>
            rw [hlw] at hp
            dsimp only at hp
            cases hfe : findEnt E A f (args.map (aev E.C A chkFuel)) with
            | some ent =>
              rw [hfe] at hp
              dsimp only at hp
              obtain ⟨f', sg, cs⟩ := ent
              cases hfc : T.c.find? (fun e => e.1 == f && e.2.1 == sg && e.2.2.1 == cs) with
              | some e =>
                rw [hfc] at hp
                dsimp only at hp
                obtain ⟨fe, sge, cse, Bc⟩ := e
                simp only [Option.some.injEq] at hp; subst hp
                have hmem := List.mem_of_find?_eq_some hfc
                have hpred := List.find?_some hfc
                simp only [Bool.and_eq_true, beq_iff_eq] at hpred
                obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hpred
                refine ⟨fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧
                  ptrsOf s = some p ∧ ArgsOK guestC Γ p sge.params vs ∧ ReqOK cse s Γ,
                  hPT.hc fe sge cse Bc hmem, ?_⟩
                intro Γ Θ s hs hig vs hvs callee
                obtain ⟨p, hG, hp', hargs, hreq⟩ := pre_at_call ha hE hcE hig hs hfe hvs callee
                rw [hCb, hHa] at hG
                rw [hCb] at hargs
                exact ⟨Γ, p, hG, hp', hargs, hreq⟩
              | none =>
                rw [hfc] at hp
                dsimp only at hp
                exact ⟨fun _ _ => True, Inv.calleeCostP_of_calleeCost (hPT.hu f B (lookup_mem_of_eq hp)),
                  fun _ _ _ _ _ _ _ _ => trivial⟩
            | none =>
              rw [hfe] at hp
              dsimp only at hp
              exact ⟨fun _ _ => True, Inv.calleeCostP_of_calleeCost (hPT.hu f B (lookup_mem_of_eq hp)),
                fun _ _ _ _ _ _ _ _ => trivial⟩

/-- Loop-free `chk`-guided cost calculator. -/
def costChk (E : CEnv) (T : CPriceTbl) (A : AEnv) : ProgHOL 64 → Option Nat
  | .skip => some 0
  | .annot _ _ => some 0
  | .tick => some 1
  | .break => some 0
  | .continue => some 0
  | .raise _ _ => some 0
  | .return _ => some 0
  | .assign _ _ _ => some 0
  | .primitive _ _ _ => some 0
  | .storeByte _ _ => some 0
  | .store32 _ _ => some 0
  | .store _ _ => some 0
  | .shMemStore _ _ _ => some 0
  | .shMemLoad _ _ _ _ => some 0
  | .extCall _ _ _ _ _ => none
  | .seq p q =>
    match chk E A p, costChk E T A p with
    | some o, some Bp =>
      match o.nrm with
      | none => some Bp
      | some A' =>
        match costChk E T A' q with
        | some Bq => some (Bp + Bq)
        | none => none
    | _, _ => none
  | .ite c p q =>
    match aev E.C A chkFuel c with
    | .cst w =>
      match decEq w 0 with
      | isTrue _ => costChk E T A q
      | isFalse _ => costChk E T A p
    | _ =>
      match costChk E T A p, costChk E T A q with
      | some Bp, some Bq => some (max Bp Bq)
      | _, _ => none
  | .dec x sh e body =>
    costChk E T ⟨setL x (bindAV sh (aev E.C A chkFuel e)) A.L, A.T⟩ body
  | .call (some (_, some _)) _ _ => none
  | .call (some (_, none)) f args =>
    match priceCall E T A f args with
    | some Bf => some (1 + Bf + 0)
    | none => none
  | .call none f args =>
    match priceCall E T A f args with
    | some Bf => some (1 + Bf + 0)
    | none => none
  | .decCall x sh f args k =>
    if (markRg f).isSome && args.isEmpty && (match sh with | .one => true | _ => false) then none
    else
      let avs := args.map (aev E.C A chkFuel)
      match findSig E A f avs, priceCall E T A f args with
      | some sg, some Bf =>
        match costChk E T (bindRes A avs sg sh x) k with
        | some Bk => some (1 + Bf + Bk)
        | none => none
      | _, _ => none
  | .while _ _ => none

/-- Soundness of `costChk` under `IG`. -/
theorem costChk_sound {a : Act σ} (ha : ActOK a guestCtx)
    {E : CEnv} (hE : E.C = a.C) (hT : CTabSound σ guestCtx a.Cb a.H E.tab)
    (hsg : E.sg = a.sg) (hcE : E.caps = a.caps) (hWS : WinSpecs σ guestCtx)
    (hCb : a.Cb = guestC) (hHa : a.H = Hooks.guestHooksR (σ := σ))
    {T : CPriceTbl} (hPT : CPriceTblSound σ T) :
    ∀ (p : ProgHOL 64) (A : AEnv) (B : Nat), costChk E T A p = some B →
      ∀ Γ Θ, Inv.CostP σ guestCtx (IG a A Γ Θ) p B
  | .skip, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost cost_skip
  | .annot _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_annot _ _)
  | .tick, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost cost_tick
  | .break, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost cost_break
  | .continue, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost cost_continue
  | .raise _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_raise _ _)
  | .return _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_return _)
  | .assign _ _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_assign _ _ _)
  | .primitive _ _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_primitive _ _ _)
  | .storeByte _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_storeByte _ _)
  | .store32 _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_store32 _ _)
  | .store _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_store _ _)
  | .shMemStore _ _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_shMemStore _ _ _)
  | .shMemLoad _ _ _ _, _, _, h, _, _ => by cases h; exact Inv.costP_of_cost (cost_shMemLoad _ _ _ _)
  | .extCall _ _ _ _ _, _, _, h, _, _ => by simp [costChk] at h
  | .while _ _, _, _, h, _, _ => by simp [costChk] at h
  | .seq p q, A, B, h, Γ, Θ => by
    simp only [costChk] at h
    cases ho : chk E A p with
    | none => rw [ho] at h; cases h
    | some o =>
      rw [ho] at h
      cases hcp : costChk E T A p with
      | none => rw [hcp] at h; cases h
      | some Bp =>
        rw [hcp] at h
        dsimp only at h
        have ihp := costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT p A Bp hcp
        cases hn : o.nrm with
        | none =>
          rw [hn] at h; simp only [Option.some.injEq] at h; subst h
          have hseq := Inv.costP_seq (R := fun _ => False) (b := q) (Bb := 0) (ihp Γ Θ)
            (fun s hs hig _ hr => by
              have H := chk_sound ha hE hT hsg hcE hWS p A o ho Γ Θ s hs hig (by rw [hr]; simp [Good])
              rw [hr] at H
              obtain ⟨B', -, -, hB', -⟩ := H
              rw [hn] at hB'; cases hB')
            (fun _ _ hf => hf.elim)
          simpa using hseq
        | some A' =>
          rw [hn] at h
          dsimp only at h
          cases hcq : costChk E T A' q with
          | none => rw [hcq] at h; cases h
          | some Bq =>
            rw [hcq] at h; simp only [Option.some.injEq] at h; subst h
            exact costP_seq_chk ha hE hT hsg hcE hWS ho hn ihp
              (costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT q A' Bq hcq) Γ Θ
  | .ite c p q, A, B, h, Γ, Θ => by
    simp only [costChk] at h
    split at h
    · rename_i w hw
      rw [hE] at hw
      split at h
      · rename_i h0 _
        subst h0
        have ihq := costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT q A B h Γ Θ
        have hite := Inv.costP_ite (Ba := 0) (Bb := B) (P := IG a A Γ Θ) (c := c) (a := p) (b := q)
          (fun s hs ⟨hig, w', hev, hne⟩ _ => by
            exfalso
            obtain ⟨p', hh, -, hl⟩ := hig
            have := aev_sound (H := a.H) hh.1 hl (ns_of ha hs) chkFuel c _ hev
            rw [hw] at this
            obtain ⟨x, hx, hxx⟩ := this
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hx
            exact hne (hx.trans hxx))
          (ihq.pre fun _ _ h => h.1)
        exact hite.mono (Nat.max_le.mpr ⟨Nat.zero_le _, le_refl _⟩)
      · rename_i h0 _
        have ihp := costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT p A B h Γ Θ
        have hite := Inv.costP_ite (Ba := B) (Bb := 0) (P := IG a A Γ Θ) (c := c) (a := p) (b := q)
          (ihp.pre fun _ _ h => h.1)
          (fun s hs ⟨hig, hev⟩ _ => by
            exfalso
            obtain ⟨p', hh, -, hl⟩ := hig
            have := aev_sound (H := a.H) hh.1 hl (ns_of ha hs) chkFuel c _ hev
            rw [hw] at this
            obtain ⟨x, hx, hxx⟩ := this
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hx
            exact h0 (hx.trans hxx).symm)
        exact hite.mono (Nat.max_le.mpr ⟨le_refl _, Nat.zero_le _⟩)
    · cases hcp : costChk E T A p with
      | none => rw [hcp] at h; cases h
      | some Bp =>
        rw [hcp] at h
        cases hcq : costChk E T A q with
        | none => rw [hcq] at h; cases h
        | some Bq =>
          rw [hcq] at h; simp only [Option.some.injEq] at h; subst h
          exact Inv.costP_ite
            ((costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT p A Bp hcp Γ Θ).pre fun _ _ h => h.1)
            ((costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT q A Bq hcq Γ Θ).pre fun _ _ h => h.1)
  | .dec x sh e body, A, B, h, Γ, Θ => by
    simp only [costChk] at h
    have ih := costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT body
      ⟨setL x (bindAV sh (aev E.C A chkFuel e)) A.L, A.T⟩ B h Γ Θ
    refine Inv.costP_dec fun s hs hig v hv hsh => ?_
    obtain ⟨p, hh, ht, hl⟩ := hig
    have hav := aev_sound (H := a.H) hh.1 hl (ns_of ha hs) chkFuel e v hv
    rw [← hE] at hav
    generalize aev E.C A chkFuel e = av at hav ih
    have hav' : VOk Γ Θ (bindAV sh av) v := by
      unfold bindAV
      cases sh with
      | one =>
        obtain ⟨w, rfl⟩ := val_of_shapeEq_one hsh
        by_cases hw : av.isWord = true
        · rw [if_pos hw]; exact hav
        · rw [if_neg hw]; exact ⟨w, rfl, trivial⟩
      | comb _ =>
        cases av with
        | wide n => exact hav
        | _ => exact shAV_vok ((shapeEqHOL_eq_true _ _).mp hsh).symm
      | named _ =>
        cases av with
        | wide n => exact hav
        | _ => exact shAV_vok ((shapeEqHOL_eq_true _ _).mp hsh).symm
    have hig1 := ig_set ha.hH ⟨p, hh, ht, hl⟩ hav' (x := x)
    exact ih.pre (fun t _ ht' => ht' ▸ hig1)
  | .call info f args, A, B, h, Γ, Θ => by
    cases info with
    | none =>
      simp only [costChk] at h
      cases hpc : priceCall E T A f args with
      | none => rw [hpc] at h; cases h
      | some Bf =>
        rw [hpc] at h; simp only [Option.some.injEq] at h; subst h
        obtain ⟨Pre, hcf, hpre⟩ := priceCall_sound ha hE hcE hCb hHa hPT hpc
        exact Inv.costP_call (Bh := 0) hcf (hpre Γ Θ) (by intro _ _ _ _ h'; cases h')
    | some p =>
      cases p with
      | mk tgt hdl =>
        cases hdl with
        | some _ => simp [costChk] at h
        | none =>
          simp only [costChk] at h
          cases hpc : priceCall E T A f args with
          | none => rw [hpc] at h; cases h
          | some Bf =>
            rw [hpc] at h; simp only [Option.some.injEq] at h; subst h
            obtain ⟨Pre, hcf, hpre⟩ := priceCall_sound ha hE hcE hCb hHa hPT hpc
            exact Inv.costP_call (Bh := 0) hcf (hpre Γ Θ) (by intro _ _ _ _ h'; cases h')
  | .decCall x sh f args k, A, B, h, Γ, Θ => by
    simp only [costChk] at h
    split_ifs at h with hbad
    cases hfs : findSig E A f (List.map (aev E.C A chkFuel) args) with
    | none => rw [hfs] at h; cases h
    | some sg =>
      rw [hfs] at h
      cases hpc : priceCall E T A f args with
      | none => rw [hpc] at h; cases h
      | some Bf =>
        rw [hpc] at h
        dsimp only at h
        cases hck : costChk E T (bindRes A (List.map (aev E.C A chkFuel) args) sg sh x) k with
        | none => rw [hck] at h; cases h
        | some Bk =>
          rw [hck] at h; simp only [Option.some.injEq] at h; subst h
          obtain ⟨Pre, hcf, hpre⟩ := priceCall_sound ha hE hcE hCb hHa hPT hpc
          have ihk := costChk_sound ha hE hT hsg hcE hWS hCb hHa hPT k
            (bindRes A (List.map (aev E.C A chkFuel) args) sg sh x) Bk hck
          obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec hfs
          have hfS := summ_funSpec (hT f sg cs hmem)
          refine Band.costP_decCall hcf (hpre Γ Θ) hfS ?_
          intro s hs hig vs hvs callee v st hR _ hsh
          obtain ⟨p, hh, ht, hl⟩ := hig
          obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
            call_core ha hE hsg hh ht hl hs hfs hvs hcs hcE hR (by simp [Good]) (by simp [Abortive])
          obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
          have hav := avs_vok (C := a.C) hlen hvok
          rw [← hE] at hav
          have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
          obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
            (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh x
          exact (ihk Γ' Θ1).pre (fun t _ ht' => ht' ▸ hig1)

/-- Lift a `costChk` verification of a `guestAst` function directly to `CondCost`. -/
theorem condCost_of_costChk {p : ShardPair} (hv : PairValid p)
    {tab : CTab} (hTab : CTabSound σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) tab)
    {sg : Sig} {caps : List Cap} (hcs : capsOK guestC sg caps = true)
    (hlen : sg.params.length = p.2.1.length)
    {T : CPriceTbl} (hPT : CPriceTblSound σ T) {B : Nat}
    (hcc : costChk ⟨upg guestC caps, tab, sg, caps⟩ T
      (initEnv p.2.1 sg.params 0 ⟨[], []⟩) p.2.2 = some B) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) p.1 sg (fun _ s Γ => ReqOK caps s Γ) B := by
  have hF := Rec.foldOK_guestR (σ := σ)
  obtain ⟨ret, hcode⟩ := hv
  have hcode' : guestCtx.code.lookup p.1 = some (p.2.1, p.2.2, ret) := by
    rw [guestCtx_code]; exact hcode
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode' hl
  rintro s hs ⟨hloc, Γ, q, hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf guestC (Hooks.guestHooksR (σ := σ)) sg caps vs s Γ q)
    hF.hH hh p.2.1 hlen hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  exact costChk_sound (E := ⟨upg guestC caps, tab, sg, caps⟩) ha rfl hTab rfl rfl hWS rfl rfl hPT p.2.2
    (initEnv p.2.1 sg.params 0 ⟨[], []⟩) B hcc Γ Θ s hs hig hgood

end InitECandidate.Solver.M6
