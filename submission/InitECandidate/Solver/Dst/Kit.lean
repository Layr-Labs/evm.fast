import InitECandidate.Solver.MemSafe.Stor4.Final
import InitECandidate.Solver.Band.Rules

/-!
# Costs at the memory-safety checker's invariant

The checker's soundness (`chk_sound`) gives the activation invariant `IG` after every checked statement;
`call_core` / `bindRes_sound` give it at a `decCall` continuation. These rules thread it through cost
judgments, so a callee whose cost is conditional on `G` (a `CondCost`) can be priced at a checked call.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type} {X : Ctx 64}

/-- The table entry `findSig` picks. -/
def findEnt (E : CEnv) (A : AEnv) (f : MlS) (avs : List AV) : Option (MlS × Sig × List Cap) :=
  E.tab.find? fun q => q.1 == f && argsChk E A q.2.1.params avs &&
    q.2.1.gw.all E.sg.gw.contains && (!q.2.1.grows || (E.sg.grows && !winOpen A)) &&
    capSub q.2.2 E.caps

theorem findEnt_spec {E : CEnv} {A : AEnv} {f f' : MlS} {avs : List AV} {sg : Sig} {cs : List Cap}
    (h : findEnt E A f avs = some (f', sg, cs)) :
    findSig E A f avs = some sg ∧ capSub cs E.caps = true := by
  refine ⟨?_, ?_⟩
  · unfold findSig; unfold findEnt at h; rw [h]; rfl
  · have hp := List.find?_some h
    simp only [Bool.and_eq_true] at hp
    exact hp.2

/-- At a checked call, the callee's summary precondition holds at the call entry. -/
theorem pre_at_call {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C) (hcE : E.caps = a.caps)
    {A : AEnv} {Γ : Gam} {Θ : List (BitVec 64 × Nat)} {s : State σ} (hig : IG a A Γ Θ s)
    (hs : InCtx s X) {f f' : MlS} {args : List (ExpHOL 64)} {sg : Sig} {cs : List Cap}
    (hfe : findEnt E A f (args.map (aev E.C A chkFuel)) = some (f', sg, cs))
    {vs : List (ValueHOL 64)} (hvs : evs s args = some vs) (callee : HolFiniteMapExact MlS (ValueHOL 64)) :
    ∃ p, G a.Cb a.H Γ (callEntryStateHOLFinite s callee) ∧
      ptrsOf (callEntryStateHOLFinite s callee) = some p ∧ ArgsOK a.Cb Γ p sg.params vs ∧
      ReqOK cs (callEntryStateHOLFinite s callee) Γ := by
  obtain ⟨hfs, hcs⟩ := findEnt_spec hfe
  obtain ⟨p, hh, ht, hl⟩ := hig
  obtain ⟨-, -, hargsc, -, -, -⟩ := findSig_spec hfs
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) args vs hvs
  obtain ⟨hargs, -⟩ := argsChk_sound ha hE hh ht hargsc hlen hvok
  have hGe : G a.Cb a.H Γ (callEntryStateHOLFinite s callee) := by
    have := G_congr (s := s) (t := callEntryStateHOLFinite s callee) ha.hH rfl rfl rfl rfl hh.1
    rw [ha.hupg] at this
    exact G_of_upg ha.hcaps this
  have hargs' : ArgsOK a.Cb Γ p sg.params vs := by rw [ha.hupg] at hargs; exact hargs
  refine ⟨p, hGe, hh.2.1, hargs', ?_⟩
  have hreq0 := req_now ha hh
  have hreq : ReqOK a.caps (callEntryStateHOLFinite s callee) Γ := hreq0
  exact req_sub (hcE ▸ hcs) hreq

/-- `G` (under the base configuration) at a checked state. -/
theorem G_of_ig {a : Act σ} (ha : ActOK a X) {A : AEnv} {Γ : Gam} {Θ : List (BitVec 64 × Nat)}
    {s : State σ} (hig : IG a A Γ Θ s) : G a.Cb a.H Γ s := by
  obtain ⟨p, hh, -, -⟩ := hig
  have := hh.1
  rw [ha.hupg] at this
  exact G_of_upg ha.hcaps this

/-- A checked statement's normal exit is checked. -/
theorem hoare_chk {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps) (hWS : WinSpecs σ X)
    {p : ProgHOL 64} {A : AEnv} {o : AOut} (h : chk E A p = some o) {B : AEnv} (hB : o.nrm = some B)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Hoare σ X (IG a A Γ Θ) p (fun r t => r = none → ∃ Γ' Θ', IG a B Γ' Θ' t) := by
  intro s hs hig _ hr
  have H := chk_sound ha hE hT hsg hcE hWS p A o h Γ Θ s hs hig (by rw [hr]; simp [Good])
  rw [hr] at H
  obtain ⟨B', Γ', Θ', hB', -, hig'⟩ := H
  rw [hB] at hB'
  cases hB'
  exact ⟨Γ', Θ', hig'⟩

/-- `p; q` with `p` checked: the cost of `q` from the checked states after `p`. -/
theorem costP_seq_chk {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps) (hWS : WinSpecs σ X)
    {p q : ProgHOL 64} {A : AEnv} {o : AOut} (h : chk E A p = some o) {B : AEnv} (hB : o.nrm = some B)
    {Bp Bq : Nat} (hp : ∀ Γ Θ, Inv.CostP σ X (IG a A Γ Θ) p Bp)
    (hq : ∀ Γ Θ, Inv.CostP σ X (IG a B Γ Θ) q Bq) (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.seq p q) (Bp + Bq) :=
  Inv.costP_seq (R := fun t => ∃ Γ' Θ', IG a B Γ' Θ' t) (hp Γ Θ)
    (hoare_chk ha hE hT hsg hcE hWS h hB Γ Θ)
    (fun t ht hR hg => by obtain ⟨Γ', Θ', hig⟩ := hR; exact hq Γ' Θ' t ht hig hg)

/-- A checked `decCall` of a callee with an unconditional cost. -/
theorem costP_dc_chk {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps)
    {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {A : AEnv}
    {sg : Sig} (hfs : findSig E A f (args.map (aev E.C A chkFuel)) = some sg) {Bf Bk : Nat}
    (hf : CalleeCost σ X f Bf)
    (hk : ∀ Γ Θ, Inv.CostP σ X (IG a (bindRes A (args.map (aev E.C A chkFuel)) sg sh x) Γ Θ) k Bk)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.decCall x sh f args k) (1 + Bf + Bk) := by
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec hfs
  have hfS := summ_funSpec (hT f sg cs hmem)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) hfS ?_
  intro s hs hig vs hvs callee v st hR hst hsh
  obtain ⟨p, hh, ht, hl⟩ := hig
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
    call_core ha hE hsg hh ht hl hs hfs hvs hcs hcE hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok
  rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh x
  refine (hk Γ' Θ1).pre ?_
  rintro t - rfl
  exact hig1

/-- A checked `decCall` of a callee with a cost conditional on `G` and the callee's capabilities. -/
theorem costP_dc_cond {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps)
    {x : MlS} {sh : ShapeHOL} {f f' : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {A : AEnv}
    {sg : Sig} {cs : List Cap}
    (hfe : findEnt E A f (args.map (aev E.C A chkFuel)) = some (f', sg, cs)) {Bf Bk : Nat}
    (hf : CondCost σ X a.Cb a.H f sg (fun _ s Γ => ReqOK cs s Γ) Bf)
    (hk : ∀ Γ Θ, Inv.CostP σ X (IG a (bindRes A (args.map (aev E.C A chkFuel)) sg sh x) Γ Θ) k Bk)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.decCall x sh f args k) (1 + Bf + Bk) := by
  have hfs := (findEnt_spec hfe).1
  obtain ⟨cs', hmem, -, -, -, hcs'⟩ := findSig_spec hfs
  have hfS := summ_funSpec (hT f sg cs' hmem)
  refine Band.costP_decCall hf ?_ hfS ?_
  · intro s hs hig vs hvs callee
    obtain ⟨p, hG, hp, hargs, hreq⟩ := pre_at_call ha hE hcE hig hs hfe hvs callee
    exact ⟨Γ, p, hG, hp, hargs, hreq⟩
  · intro s hs hig vs hvs callee v st hR hst hsh
    obtain ⟨p, hh, ht, hl⟩ := hig
    obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
      call_core ha hE hsg hh ht hl hs hfs hvs hcs' hcE hR (by simp [Good]) (by simp [Abortive])
    obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
    have hav := avs_vok (C := a.C) hlen hvok
    rw [← hE] at hav
    have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
    obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
      (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh x
    refine (hk Γ' Θ1).pre ?_
    rintro t - rfl
    exact hig1

/-- A checked `decCall` of a callee whose cost is conditional on `G` alone (no extra caps/args needed). -/
theorem costP_dc_G {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps)
    {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {A : AEnv}
    {sg : Sig} (hfs : findSig E A f (args.map (aev E.C A chkFuel)) = some sg) {Bf Bk : Nat}
    (hf : Inv.CalleeCostP σ X f (fun _ s => ∃ Γ p, G a.Cb a.H Γ s ∧ ptrsOf s = some p) Bf)
    (hk : ∀ Γ Θ, Inv.CostP σ X (IG a (bindRes A (args.map (aev E.C A chkFuel)) sg sh x) Γ Θ) k Bk)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.decCall x sh f args k) (1 + Bf + Bk) := by
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec hfs
  have hfS := summ_funSpec (hT f sg cs hmem)
  refine Band.costP_decCall hf ?_ hfS ?_
  · intro s _ hig _ _ callee
    obtain ⟨p, hh, -, -⟩ := hig
    have hGe : G a.Cb a.H Γ (callEntryStateHOLFinite s callee) := by
      have := G_congr (s := s) (t := callEntryStateHOLFinite s callee) ha.hH rfl rfl rfl rfl hh.1
      rw [ha.hupg] at this
      exact G_of_upg ha.hcaps this
    exact ⟨Γ, p, hGe, hh.2.1⟩
  · intro s hs hig vs hvs callee v st hR hst hsh
    obtain ⟨p, hh, ht, hl⟩ := hig
    obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
      call_core ha hE hsg hh ht hl hs hfs hvs hcs hcE hR (by simp [Good]) (by simp [Abortive])
    obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
    have hav := avs_vok (C := a.C) hlen hvok
    rw [← hE] at hav
    have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
    obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
      (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh x
    refine (hk Γ' Θ1).pre ?_
    rintro t - rfl
    exact hig1

/-- A checked call statement of a callee with a cost conditional on `G` and the callee's capabilities. -/
theorem costP_call_chk {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C) (hcE : E.caps = a.caps)
    {f f' : MlS} {args : List (ExpHOL 64)} {A : AEnv} {sg : Sig} {cs : List Cap}
    (hfe : findEnt E A f (args.map (aev E.C A chkFuel)) = some (f', sg, cs)) {B : Nat}
    (hc : CondCost σ X a.Cb a.H f sg (fun _ s Γ => ReqOK cs s Γ) B)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.call (some (none, none)) f args) (1 + B + 0) := by
  refine Inv.costP_callD hc ?_
  intro s hs hig vs hvs callee
  obtain ⟨p, hG, hp, hargs, hreq⟩ := pre_at_call ha hE hcE hig hs hfe hvs callee
  exact ⟨Γ, p, hG, hp, hargs, hreq⟩

/-- `costP_seq_chk` with the checked exit environment named by `chk`'s output. -/
theorem costP_seq_chk' {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps) (hWS : WinSpecs σ X)
    {p q : ProgHOL 64} {A B : AEnv} (h : (chk E A p).bind AOut.nrm = some B)
    {Bp Bq : Nat} (hp : ∀ Γ Θ, Inv.CostP σ X (IG a A Γ Θ) p Bp)
    (hq : ∀ Γ Θ, Inv.CostP σ X (IG a B Γ Θ) q Bq) (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.seq p q) (Bp + Bq) := by
  cases ho : chk E A p with
  | none => rw [ho] at h; cases h
  | some o =>
    rw [ho] at h
    exact costP_seq_chk ha hE hT hsg hcE hWS ho h hp hq Γ Θ

/-- `costP_call_chk` for a callee whose conditional cost holds at every table entry `findEnt` may pick. -/
theorem costP_call_chk' {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C) (hcE : E.caps = a.caps)
    {f : MlS} {args : List (ExpHOL 64)} {A : AEnv}
    (hfe : (findEnt E A f (args.map (aev E.C A chkFuel))).isSome = true) {B : Nat}
    (hc : ∀ f' sg cs, findEnt E A f (args.map (aev E.C A chkFuel)) = some (f', sg, cs) →
      CondCost σ X a.Cb a.H f sg (fun _ s Γ => ReqOK cs s Γ) B)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (IG a A Γ Θ) (.call (some (none, none)) f args) (1 + B + 0) := by
  obtain ⟨⟨f', sg, cs⟩, he⟩ := Option.isSome_iff_exists.mp hfe
  exact costP_call_chk ha hE hcE he (hc f' sg cs he) Γ Θ

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.costP_dc_chk
#print axioms InitECandidate.Solver.Dst.costP_call_chk
#print axioms InitECandidate.Solver.Dst.costP_seq_chk
