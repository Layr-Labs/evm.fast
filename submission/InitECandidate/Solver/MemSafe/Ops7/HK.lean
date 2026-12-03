import InitECandidate.Solver.MemSafe.Ops7.Kit
import InitECandidate.Solver.MemSafe.Frames.GcrC2

/-! # The create kit, paired (`HC`): every step carries its callee price -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Ops7
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

section calls
variable {Q : Option (PanSemResultExact 64) → State σ → Prop}

/-- **`var rn = f(args); k`**, paired, the callee priced by `CalleeCostP` with its entry fact. -/
theorem hcq_decCall {f rn : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hf : FunSpec σ guestCtx f R) {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hc : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hQ : ∀ ro (t : State σ) (l : Locs), Q ro t → Q ro { t with locals := l }) {u0 : State σ}
    (hpre : ∀ vs, evs u0 args = some vs → ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee))
    (habn : ∀ vs, evs u0 args = some vs → ∀ callee r st,
      R vs (callEntryStateHOLFinite u0 callee) r st → Abn r → Q (some r) st)
    (hk : ∀ vs, evs u0 args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite u0 callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args k) Q (1 + Bf + Bk) := by
  refine hc_decCall hf hc (fun s _ hs vs hvs callee => by subst s; exact hpre vs hvs callee) ?_ ?_
  · intro s _ hs vs hvs callee v st hR _ hsh
    subst s
    exact hc_conseq (hk vs hvs callee v st hR hsh) (fun _ _ h => h)
      fun r t _ _ hq => hQ r t _ hq
  · intro s _ hs vs hvs callee r st hR _ habn'
    subst s
    exact hQ _ _ _ (habn vs hvs callee r st hR habn')

/-- **`f(args); k`**, paired. -/
theorem hcq_callD {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hf : FunSpec σ guestCtx f R) {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hc : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hQ : ∀ r (t : State σ) (l : Locs), Q (some r) t → Q (some r) { t with locals := l })
    {u0 : State σ}
    (hpre : ∀ vs, evs u0 args = some vs → ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee))
    (habn : ∀ vs, evs u0 args = some vs → ∀ callee r st,
      R vs (callEntryStateHOLFinite u0 callee) r st → Abn r → Q (some r) st)
    (hk : ∀ vs, evs u0 args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite u0 callee) (.returned v) st →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD f args) k) Q ((1 + Bf + 0) + Bk) := by
  refine hc_seq (R := fun ro t => (ro = none ∧ ∃ vs callee v st, evs u0 args = some vs ∧
      R vs (callEntryStateHOLFinite u0 callee) (.returned v) st ∧
      t = { st with locals := u0.locals }) ∨ (ro ≠ none ∧ Q ro t))
    (hc_callD hf hc (fun s _ hs vs hvs callee => by subst s; exact hpre vs hvs callee) ?_ ?_) ?_
    (hc_pt fun t hP => ?_)
  · intro s _ hs vs hvs callee v st hR _
    subst s
    exact Or.inl ⟨rfl, vs, callee, v, st, hvs, hR, rfl⟩
  · intro s _ hs vs hvs callee r st hR _ habn'
    subst s
    exact Or.inr ⟨by simp, hQ _ _ _ (habn vs hvs callee r st hR habn')⟩
  · intro r t _ hr _ h
    rcases h with ⟨h, -⟩ | ⟨-, h⟩
    · exact absurd h hr
    · exact h
  · rcases hP with ⟨-, vs, callee, v, st, hvs, hR, rfl⟩ | ⟨h, -⟩
    · exact hk vs hvs callee v st hR
    · exact absurd rfl h

end calls

section steps
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

/-- **`var rn = f(args); k`** for a pure callee. -/
theorem hcq_pure {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOK Γ0 s0 p0 fs Q) {f rn : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Rv : List (ValueHOL 64) → State σ → ValueHOL 64 → Prop}
    (hpf : Struct.PureR σ guestCtx f Rv) {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx f Bf) {u0 : State σ}
    (hk : ∀ vs, evs u0 args = some vs → ∀ callee v (st : State σ),
      st.memory = u0.memory → st.globals = u0.globals → st.memaddrs = u0.memaddrs →
      st.be = u0.be → Rv vs (callEntryStateHOLFinite u0 callee) v →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args k) Q (1 + Bf + Bk) := by
  refine hcq_decCall (Q := Q) (FunSpec.and hpf (funSpec_dom f)) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) hQ.loc (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, _⟩ habn
    obtain ⟨-, -, v, hv, -⟩ := hR (abn_good habn)
    exact absurd hv (Struct.abn_ne_ret habn v)
  · intro vs hvs callee v st ⟨hR, hd⟩ hsh
    obtain ⟨hm, hg, v', hv', hRv⟩ := hR (by simp [Good])
    cases hv'
    exact hk vs hvs callee v st hm hg hd.1 hd.2 hRv hsh

/-- **`var rn = stack_pop(); k`** from `KCall [] 0`: `SP < CAP` afterwards, `CAP` and `MEM_LEN`
kept. -/
theorem hcq_pop (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {rn : MlS} {k : ProgHOL 64}
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "stack_pop") Bf) {u0 : State σ} (hu : KC [] 0 u0)
    (hk : ∀ (v : ValueHOL 64) (st : State σ), KC [] 0 st → (∃ ws, ws.length = 4 ∧ v = wv ws) →
      (fld st.memory e 16).toNat < (fld st.memory e 232).toNat →
      fld st.memory e 232 = fld u0.memory e 232 → fld st.memory e 32 = fld u0.memory e 32 →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn (shK 4) (nm "stack_pop") [] k) QC (1 + Bf + Bk) := by
  obtain ⟨R, hRf, hstep⟩ := callSem_gE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs false false
    (nm "stack_pop") [] pop_cl
  have hgk := kcall_gk hu
  have he : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs hgk)
  refine hcq_decCall (Q := QC) (FunSpec.and hRf popSpecC) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun ro t l h => qcall_loc h l) (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, _⟩ habn
    exact fun r' hr' hna => by
      cases hr'
      have hk1 := hstep u0 hgk vs hvs callee r st hR (good_of_abn habn) hna
      rw [cbd_abn habn] at hk1
      exact qcall_of_gk ha0 hk1 (by rw [rbd_abn habn]) r rfl hna
  · intro vs hvs callee v st ⟨hR, hP⟩ hsh
    have hk1 := hstep u0 hgk vs hvs callee _ st hR (by simp [Good]) (not_abortive_ret v)
    have hP' := hP (by simp [Good]) ⟨e, 0, 0⟩ he
    obtain ⟨hgl, hcase⟩ := hP'
    rcases hcase with ⟨hr, -⟩ | ⟨v', hr, hsp, hm⟩
    · cases hr
    have hSP := gk_stk hfs hgk
    refine hk v st (kcall_of_gk hk1) (eq_wv_of_shapeEq' hsh) ?_ ?_ ?_
    · have h16 : fld st.memory e 16 = fld u0.memory e 16 - 1 := by
        rw [hm]; exact fld_upd_eq (q := e) (k := 16) _
      have h232 : fld st.memory e 232 = fld u0.memory e 232 := by
        rw [hm]
        exact fld_upd_ne (q := e) (k := 16) (k' := 232) _ (off_ne e (by decide) (by decide) (by decide))
      have hsp' : fld u0.memory e 16 ≠ 0 := hsp
      have hne : (fld u0.memory e 16).toNat ≠ 0 := fun h =>
        hsp' (BitVec.eq_of_toNat_eq (by rw [h]; rfl))
      have h1 : (1 : BitVec 64) ≤ fld u0.memory e 16 := by
        rw [BitVec.le_def, show (1 : BitVec 64).toNat = 1 from rfl]; omega
      rw [h16, h232, BitVec.toNat_sub_of_le h1, show (1 : BitVec 64).toNat = 1 from rfl]
      omega
    · rw [hm]; exact fld_upd_ne (q := e) (k := 16) (k' := 232) _ (off_ne e (by decide) (by decide) (by decide))
    · rw [hm]; exact fld_upd_ne (q := e) (k := 16) (k' := 32) _ (off_ne e (by decide) (by decide) (by decide))

/-- **`var rn = f(args); k`** for a tab26 callee, with an extra value spec `Rx`. -/
theorem hcq_tab (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {E : GEnv}
    (hgw : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {f : MlS} {sg : Sig} {cs : List Cap} {n : Nat}
    (hmem : (f, sg, cs) ∈ ShardsJL.tab26) (hkf : KeepsFp σ guestCtx f)
    (hok : PlainOKB E f sg cs n)
    {Rx : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hx : FunSpec σ guestCtx f Rx) {rn : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx f Bf) {u0 : State σ} (hu : KC Bs d u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ArgsOK guestC Γ1 p1 sg.params vs)
    (hk : ∀ vs, evs u0 args = some vs → ∀ callee v (st : State σ), KC Bs d st →
      (∀ j ∈ evProtSlots, j ∉ evKs cs → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      Rx vs (callEntryStateHOLFinite u0 callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args k) QC (1 + Bf + Bk) := by
  refine hcq_decCall (Q := QC)
    (FunSpec.and (FunSpec.and (sumSpecA_relX (tabJL_guestR f sg cs hmem)) hkf) hx)
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf)
    (fun ro t l h => qcall_loc h l) (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨⟨hR, hfk⟩, _⟩ habn
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hk1, -⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR (hfk (good_of_abn habn) hna)
        (good_of_abn habn) hna
      exact qcall_of_gk ha0 (kcall_gk hk1) (by rw [rbd_abn habn]; exact Nat.zero_le _) r rfl hna
  · intro vs hvs callee v st ⟨⟨hR, hfk⟩, hRx⟩ hsh
    obtain ⟨hk1, hkE, hkX⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    exact hk vs hvs callee v st hk1 hkE hkX hRx hsh

/-- **`f(args); k`** for a tab26 callee. -/
theorem hcq_tabC (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOKC Γ0 s0 p0 fs Q) {E : GEnv}
    (hgw : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {f : MlS} {sg : Sig} {cs : List Cap} {n : Nat}
    (hmem : (f, sg, cs) ∈ ShardsJL.tab26) (hkf : KeepsFp σ guestCtx f)
    (hok : PlainOKB E f sg cs n) {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx f Bf)
    {u0 : State σ} (hu : KC Bs d u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ArgsOK guestC Γ1 p1 sg.params vs)
    (hk : ∀ (st : State σ), KC Bs d st →
      (∀ j ∈ evProtSlots, j ∉ evKs cs → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD f args) k) Q ((1 + Bf + 0) + Bk) := by
  refine hcq_callD (Q := Q)
    (FunSpec.and (sumSpecA_relX (tabJL_guestR f sg cs hmem)) hkf)
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf)
    hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    exact hQ.abn r st Bs d habn fun hna => (kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (good_of_abn habn) hna) (good_of_abn habn) hna).1
  · intro vs hvs callee v st ⟨hR, hfk⟩
    obtain ⟨hk1, hkE, hkX⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    exact hk st hk1 hkE hkX

/-- **`charge_gas(x); k`** on `KCall`. -/
theorem hcq_charge (hfs : fs = (e, c) :: rest) (hP : Phi s0 < 2 ^ 64)
    {Q : Option (PanSemResultExact 64) → State σ → Prop} (hQ : PostOKC Γ0 s0 p0 fs Q)
    {x : ExpHOL 64} {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {a : BitVec 64}
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "charge_gas") Bf)
    {u0 : State σ} (hu : KC Bs d u0) (hx : ev u0 x = some (.val (.word a)))
    (hk : ∀ st : State σ, KC Bs (d + a.toNat) st → a.toNat + 1 < 2 ^ 64 →
      a ≤ fld u0.memory e 64 → st.memory = chargeMem u0.memory e a → st.globals = u0.globals →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD (nm "charge_gas") [x]) k) Q ((1 + Bf + 0) + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hspec := FunSpec.and (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec
    (charge_evSpec (σ := σ) guestCtx_code hF))) charge_fp) (charge_sumSpec guestCtx_code hF))
    (FunSpec.and (charge_spec (σ := σ) guestCtx_code) (funSpec_dom (σ := σ) (X := guestCtx) _))
  have hvs0 : evs u0 [x] = some [.val (.word a)] := evs_cons hx evs_nil
  refine hcq_callD (Q := Q) hspec (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨⟨⟨hR, hfk⟩, hΦR⟩, _⟩ habn
    exact hQ.abn r st Bs d habn fun hna => (kcall_charge hfs hu hvs hR (hfk (good_of_abn habn) hna)
      hΦR (good_of_abn habn) hna).1
  · intro vs hvs callee v st ⟨⟨⟨hR, hfk⟩, hΦR⟩, hC, _⟩
    rw [hvs0] at hvs
    cases hvs
    have hg : Good (some (PanSemResultExact.returned v)) := by simp [Good]
    obtain ⟨hk1, hret⟩ := kcall_charge hfs hu hvs0 hR (hfk hg (not_abortive_ret v)) hΦR hg
      (not_abortive_ret v)
    obtain ⟨a', ha', hΦa⟩ := hret v rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at ha'
    subst ha'
    have hpos : 1 ≤ Phi st := by
      obtain ⟨-, ⟨Γ2, p2, -, hch2, -⟩, -⟩ := hk1
      rw [phi_eq hch2.chain, hfs, wsum_cons]; have := wt_pos st.memory (e, c); omega
    obtain ⟨e', a'', hva, he', hgl, hcase⟩ := hC hg
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hva
    subst hva
    have he'' : e' = e := by
      have := gk_gword hfs (kcall_gk hu)
      exact Option.some.inj (he'.symm.trans this)
    subst he''
    rcases hcase with ⟨hr, -, -⟩ | ⟨-, hle, hm⟩
    · cases hr
    obtain ⟨-, -, hΦu, -⟩ := hu
    refine hk st ⟨hk1.1, hk1.2.1, by omega, hk1.2.2.2⟩ (by omega) hle hm hgl

/-- **`extend_memory(x); k`** on `KCall []`. -/
theorem hcq_em (hfs : fs = (e, c) :: rest) {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat}
    {X : BitVec 64} {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "extend_memory") Bf)
    {u0 : State σ} (hu : KC [] d u0) (hx : ev u0 x = some (.val (.word X)))
    (h32 : X.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X.toNat ≤ 2 ^ 40)
    (hk : ∀ st : State σ, KC [] d st →
      (fld st.memory e 32).toNat = (fld u0.memory e 32).toNat + X.toNat →
      (∀ j ∈ evProtSlots, j ∉ [4, 5] → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD (nm "extend_memory") [x]) k) QC ((1 + Bf + 0) + Bk) := by
  have hvs0 : evs u0 [x] = some [.val (.word X)] := evs_cons hx evs_nil
  refine hcq_callD (Q := QC) (funSpec_em (σ := σ)) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun ro t l h => qcall_loc h l) (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st hR habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨⟨v, hv⟩, -⟩ := gk_em hfs (kcall_gk hu) h32 hb hR (good_of_abn habn) hna
      exact absurd hv (Struct.abn_ne_ret habn v)
  · intro vs hvs callee v st hR
    rw [hvs0] at hvs
    cases hvs
    obtain ⟨-, hk1, hlen, hkeep⟩ := gk_em hfs (kcall_gk hu) h32 hb hR (by simp [Good])
      (not_abortive_ret v)
    exact hk st (kcall_of_gk hk1) hlen hkeep

/-- **`st ev + k, e1; kont`** into a driver slot `j ∉ {8, 24, 13}` on `KCall []`. -/
theorem hcq_st (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {j k : Nat} (hk : k = 8 * j) (hj : j ∈ evDriverSlots)
    (hj8 : j ≠ 8) (hj24 : j ≠ 24) (hj13 : j ≠ 13) {e1 : ExpHOL 64} {kont : ProgHOL 64}
    {d : Nat} {Bs' Bk : Nat} (hcs : Cost σ guestCtx (stG "ev" k e1) Bs') {u0 : State σ} (hu : KC [] d u0)
    (hx : ∀ v, ev u0 e1 = some v → ∃ x, v = .val (.word x))
    (hc : ∀ (x : BitVec 64) (st : State σ), KC [] d st →
      st.memory = upd u0.memory (e + BitVec.ofNat 64 k) x →
      st.locals = u0.locals → HC σ guestCtx (fun t => t = st) kont Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (stG "ev" k e1) kont) Q (Bs' + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hgk := kcall_gk hu
  refine hc_seq (R := fun ro t => ro = none ∧ ∃ x, KC [] d t ∧
      t.memory = upd u0.memory (e + BitVec.ofNat 64 k) x ∧ t.locals = u0.locals)
    (hc_cost ?_ hcs) (fun r t _ hr _ h => absurd h.1 hr)
    (hc_pt fun t ⟨_, x, h1, h2, h3⟩ => hc x t h1 h2 h3)
  refine hoareG_stG fun s _ hs G v hG hv => ?_
  subst s
  rw [gk_gword hfs hgk, Option.some.injEq] at hG
  subst hG
  obtain ⟨x, rfl⟩ := hx v hv
  refine ⟨x, rfl, fun _ => ⟨rfl, x, ?_, rfl, rfl⟩⟩
  subst hk
  exact kcall_of_gk (gk_topOther hF hfs hgk hj hj8 hj24 hj13 rfl rfl rfl rfl)


end steps

/-- **The tail** `if started == 0 { pc_add(1) }; return 0` from `KF1`. -/
theorem hcq_tail {Γ0 : Gam} {s0 u0 : State σ} {Bpc Br : Nat}
    (hcpc : CalleeCost σ guestCtx (nm "pc_add") Bpc) (hcr : Cost σ guestCtx (.return (cw 0)) Br)
    (h : KF1 Γ0 s0 u0) :
    HC σ guestCtx (fun t => t = u0) callTail (QCall Γ0 s0) (max (1 + Bpc + 0) 0 + Br) := by
  refine hc_seq (R := fun ro t => (ro = none ∧ KF1 Γ0 s0 t) ∨ (ro ≠ none ∧ QCall Γ0 s0 ro t))
    ?_ (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · refine hc_ite ?_ (hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, by rw [ht]; exact h⟩)
    refine hc_callD (FunSpec.and (sumSpecA_relX (tabJL_guestR _ _ _ pc_mem)) pc_fp) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcpc) (fun _ _ _ _ _ _ => trivial) ?_ ?_
    · intro s _ ⟨hs, _⟩ vs hvs callee v st ⟨hR, hfk⟩ _
      subst hs
      have hlen : vs.length = 1 := by rw [evs_len hvs]; rfl
      exact Or.inl ⟨rfl, kf1_congr (kf1_pc h hlen hR (hfk (by simp [Good]) (not_abortive_ret v))
        (by simp [Good]) (not_abortive_ret v)) rfl rfl rfl rfl⟩
    · intro s _ ⟨hs, _⟩ vs hvs callee r st ⟨hR, hfk⟩ _ habn
      subst hs
      have hlen : vs.length = 1 := by rw [evs_len hvs]; rfl
      refine Or.inr ⟨by simp, fun r' hr' hna => ?_⟩
      cases hr'
      exact qcall_of_kf1 (Γ0 := Γ0) (kf1_congr (t := emptyLocalsHOLFinite st)
        (kf1_pc h hlen hR (hfk (good_of_abn habn) hna) (good_of_abn habn) hna) rfl rfl rfl rfl)
        r r rfl hna
  · refine hc_cost (hoareG_return fun t _ ht v _ => ?_) hcr
    rcases ht with ⟨-, hk⟩ | ⟨h', -⟩
    · exact qcall_of_kf1 (Γ0 := Γ0) (kf1_congr (t := emptyLocalsHOLFinite t) hk rfl rfl rfl rfl) _
    · exact absurd rfl h'

section win
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)]

local notation "WJ" => WinI (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 fs

/-- **`var q = alloc(x); k`** in a window, against a `PostOK` post. -/
theorem hcq_winAlloc (hfs : fs = (e, c) :: rest)
    {Q : Option (PanSemResultExact 64) → State σ → Prop} (hQ : PostOK Γ0 s0 p0 fs Q)
    {d : Nat} {um : State σ} {m : BitVec 64} {Γc : Gam} {pc : Ptrs} {u0 : State σ}
    (hw : WJ d um m Γc pc u0) {x : ExpHOL 64} {N : BitVec 64}
    (hx : ev u0 x = some (.val (.word N))) {rn : MlS} {k : ProgHOL 64} {Bf Bk : Nat}
    (hcf : CalleeCost σ guestCtx (nm "alloc") Bf)
    (hk : ∀ (st : State σ) (q : BitVec 64) (pc' : Ptrs),
      st.memory = u0.memory → pc.Mono pc' →
      WJ d um m Γc pc' (setVarHOLFinite rn (.val (.word q)) { st with locals := u0.locals }) →
      q.toNat % 8 = 0 → q.toNat + N.toNat ≤ heapEnd → TmpBuf Γc pc' q.toNat N.toNat →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn (.val (.word q))
        { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn .one (nm "alloc") [x] k) Q (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hf := funSpec_and (allocSpec_alloc (σ := σ) guestCtx_code) (funSpec_be' (nm "alloc"))
  obtain ⟨hGu, hpu⟩ := winI_G hw
  obtain ⟨qq, hqq, hordc, hLc, -⟩ := id hGu
  obtain rfl : pc = qq := Option.some.inj (hpu.symm.trans hqq)
  refine hc_decCall hf (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s hs hP vs hvs callee v st ⟨hR, hbe⟩ hctx hsh
    subst hP
    have hvs' : vs = [.val (.word N)] := by
      rw [evs_cons hx evs_nil] at hvs; simp only [Option.some.injEq] at hvs; exact hvs.symm
    obtain ⟨hm, hgl, p', hp', hord', hmono, hret⟩ :=
      hR (by simp [Good]) N pc hvs' ((ptrsOf_congr rfl).trans hpu) hordc
    have hd : st.memaddrs = s.memaddrs := hctx.2.1.trans hs.2.1.symm
    obtain ⟨q, hv, hq8, hlive, hnotal⟩ := hret v rfl
    subst hv
    obtain ⟨hW, -⟩ := winI_alloc hF.hooks hw
      (t := setVarHOLFinite rn (.val (.word q)) { st with locals := s.locals }) hm hgl hd hbe hp'
      hord' hmono
    have hbuf : TmpBuf Γc p' q.toNat N.toNat := by
      refine ⟨⟨hlive.1, hlive.2⟩, ?_⟩
      rintro a ⟨ha8, hl, hh⟩
      refine ⟨fun hin => ?_, Helpers.allocated_of_live hlive (by omega) (by omega)⟩
      exact hnotal a.toNat (by omega) (by omega) (Helpers.allocated_of_inObj hLc hin)
    have hbnd : q.toNat + N.toNat ≤ heapEnd := by
      have h1 := hlive.2
      have h2 := hord'.2.1
      omega
    exact hc_conseq (hk st q p' hm hmono hW hq8 hbnd hbuf) (fun _ _ h => h)
      fun r t _ _ hq => hQ.loc r t _ hq
  · intro s hs hP vs hvs callee r st ⟨hR, hbe⟩ hctx habn
    subst hP
    have hvs' : vs = [.val (.word N)] := by
      rw [evs_cons hx evs_nil] at hvs; simp only [Option.some.injEq] at hvs; exact hvs.symm
    obtain ⟨hm, hgl, p', hp', hord', hmono, -⟩ :=
      hR (good_of_abn habn) N pc hvs' ((ptrsOf_congr rfl).trans hpu) hordc
    have hd : st.memaddrs = s.memaddrs := hctx.2.1.trans hs.2.1.symm
    obtain ⟨hW, -⟩ := winI_alloc hF.hooks hw hm hgl hd hbe hp' hord' hmono
    exact hQ.abn r _ [] d habn fun hna =>
      kcall_congr (kcall_of_gk (gk_of_win hF hfs hW)) rfl rfl rfl rfl

/-- **`f(args); k`** for a plain `tab26` callee inside a window, against a `PostOK` post. -/
theorem hcq_winCall (hfs : fs = (e, c) :: rest)
    {Q : Option (PanSemResultExact 64) → State σ → Prop} (hQ : PostOK Γ0 s0 p0 fs Q)
    {f : MlS} {sg : Sig} (hgw : sg.gw = [])
    (hgr : sg.grows = false) (hmem : (f, sg, ([] : List Cap)) ∈ ShardsJL.tab26)
    (hfp : KeepsFp σ guestCtx f) {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bf Bk : Nat}
    (hcf : CalleeCost σ guestCtx f Bf)
    {d : Nat} {um : State σ} {m : BitVec 64} {Γc : Gam} {pc : Ptrs} {u0 : State σ}
    (hw : WJ d um m Γc pc u0)
    (hargs : ∀ vs, evs u0 args = some vs → ArgsOK guestC Γc pc sg.params vs)
    (hk : ∀ t : State σ, t.locals = u0.locals →
      (∃ Γ2 p2, WJ d um m Γ2 p2 t ∧ ∀ b n, TmpBuf Γc pc b n → TmpBuf Γ2 p2 b n) →
      HC σ guestCtx (fun s => s = t) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD f args) k) Q ((1 + Bf + 0) + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hspec := tabJL_guestR (σ := σ) f sg [] hmem
  refine hc_seq (R := fun ro t => (ro = none ∧ t.locals = u0.locals ∧
        ∃ Γ2 p2, WJ d um m Γ2 p2 t ∧ ∀ b n, TmpBuf Γc pc b n → TmpBuf Γ2 p2 b n) ∨
      (ro ≠ none ∧ Q ro t))
    (hc_callD (FunSpec.and (sumSpecA_relX hspec) hfp) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun _ _ _ _ _ _ => trivial) ?_ ?_)
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2))
    ?_
  · intro u _ hu vs hvs callee v st ⟨hR, hfk⟩ _
    subst hu
    obtain ⟨Γ2, p2, hw2, htr⟩ := win_stepT hF.hooks hgw hgr hw (hargs vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    exact Or.inl ⟨rfl, rfl, Γ2, p2, winI_congr hF.hooks hw2 rfl rfl rfl rfl, htr⟩
  · intro u _ hu vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hu
    refine Or.inr ⟨by simp, ?_⟩
    exact hQ.abn r _ [] d habn fun hna => by
      obtain ⟨Γ2, p2, hw2, -⟩ := win_stepT hF.hooks hgw hgr hw (hargs vs hvs) hR
        (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact kcall_congr (kcall_of_gk (gk_of_win hF hfs hw2)) rfl rfl rfl rfl
  · refine hc_pt fun t hP => ?_
    rcases hP with ⟨-, hl, hex⟩ | ⟨h, -⟩
    · exact hk t hl hex
    · exact absurd rfl h

end win

section steps2
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

/-- **`f(args); k`** for a callee with a hypothesized capability summary, on `KCall`. -/
theorem hcq_tabH (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOKC Γ0 s0 p0 fs Q) {E : GEnv}
    (hgw : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {f : MlS} {sg : Sig} {cs : List Cap} {n : Nat}
    (hS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg cs)
    (hkf : KeepsFp σ guestCtx f)
    (hok : PlainOKB E f sg cs n) {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx f Bf)
    {u0 : State σ} (hu : KC Bs d u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ArgsOK guestC Γ1 p1 sg.params vs)
    (hk : ∀ (st : State σ), KC Bs d st →
      (∀ j ∈ evProtSlots, j ∉ evKs cs → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD f args) k) Q ((1 + Bf + 0) + Bk) := by
  refine hcq_callD (Q := Q)
    (FunSpec.and (sumSpecA_relX hS) hkf) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf)
    hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    exact hQ.abn r st Bs d habn fun hna => (kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (good_of_abn habn) hna) (good_of_abn habn) hna).1
  · intro vs hvs callee v st ⟨hR, hfk⟩
    obtain ⟨hk1, hkE, hkX⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    exact hk st hk1 hkE hkX

/-- **`var n = e; k`** on `KCall`, paired. -/
theorem hcq_dec {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : ∀ ro (t : State σ) (l : Locs), Q ro t → Q ro { t with locals := l })
    {n : MlS} {sh : ShapeHOL} {ex : ExpHOL 64} {k : ProgHOL 64} {u0 : State σ} {Bk : Nat}
    (hk : ∀ v, ev u0 ex = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HC σ guestCtx (fun t => t = setVarHOLFinite n v u0) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.dec n sh ex k) Q Bk :=
  hc_dec fun s _ hs v hv hsh => by
    subst hs
    exact hc_conseq (hk v hv hsh) (fun _ _ h => h) (fun r t _ _ h => hQ r _ _ h)

end steps2

end InitECandidate.Solver.MemSafe.Ops7
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_decCall
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_callD
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_pure
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_pop
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_tab
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_tabC
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_charge
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_em
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_st
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_tail
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_winAlloc
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_winCall
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_tabH
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_dec
