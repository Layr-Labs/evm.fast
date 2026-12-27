import InitECandidate.Solver.MemSafe.Frames.GcrC2
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.M6.GetAcctG

/-! # `generic_create` paired: the body walk with `increment_nonce` / `start_child` under `G` -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type} {X : Ctx 64}

/-- `generic_create`'s callee prices: the walker tables, and `increment_nonce` / `start_child`
under `G`. -/
structure GcrCosts (σ : Type) (X : Ctx 64) (H : Hooks σ) (M : Nat) (gwS : List MlS)
    (Binc Bsc : Nat) : Prop where
  W : ∀ {p : ProgHOL 64} {B : Nat}, InitECandidate.Solver.Walk.costFinH23 p = some B → Cost σ X p B
  F : ∀ {f : MlS} {B : Nat}, InitECandidate.Solver.Walk.hFind23 f = some B → CalleeCost σ X f B
  inc : CondCost σ X guestC H (nm "increment_nonce") ⟨[.buf 20], [], [Hooks.gJn], true⟩
    (fun _ s _ => JrNZ s) Binc
  sc : CondCost σ X guestC H (nm "start_child") (sgSC gwS)
    (PreSCX guestC guestSt tEV tCK M NewPreG XPG) Bsc
  dep : CondCost σ X guestC H (nm "account_deployable") M6.GetAcctG.gaSig
    (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) M6.GetAcctG.bAdG
  al : CondCost σ X guestC H (nm "is_account_alive") M6.GetAcctG.gaSig
    (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) M6.GetAcctG.bIaaG
  ga : CondCost σ X guestC H (nm "get_account") M6.GetAcctG.gaSig
    (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) M6.GetAcctG.bGaG

def bMarksG (Bsc : Nat) : Nat := 1 + 0 + (1 + 0 + (1 + 9663676434 + ((1 + Bsc + 0) + 0)))
def bTailG (Binc Bsc : Nat) : Nat := 0 + ((1 + Binc + 0) + bMarksG Bsc)
def bUndepG (Binc : Nat) : Nat := (1 + Binc + 0) + (0 + (max 2 0 + 9663676434))
def bGasG (Binc Bsc : Nat) : Nat :=
  0 + (1 + M6.GetAcctG.bAdG + (max (bUndepG Binc) 0 + bTailG Binc Bsc))
def bAliveG (Binc Bsc : Nat) : Nat :=
  (1 + 180388626655 + 0) + (1 + M6.GetAcctG.bIaaG + (max (0 + 2) 0 + bGasG Binc Bsc))
def bAcctG (Binc Bsc : Nat) : Nat :=
  1 + M6.GetAcctG.bGaG + (1 + 0 + (max 9663676434 0 + bAliveG Binc Bsc))
def bBodyG (Binc Bsc : Nat) : Nat :=
  max 0 0 + ((1 + 9663676433 + 0) + bAcctG Binc Bsc)

section
variable {H : Hooks σ} (hD : DrvCfg guestC H tEV tCK) {gw : List MlS} {Γ0 : Gam} {s0 : State σ}
  {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
variable [Fact (ChainOf s0 fs)]
include hD hfs

/-- **A `ks = []` call from a `KG` state.** -/
theorem hc_kgC0 {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ}
    (hspec : SumSpecA σ X guestC H f sg Pre PW Q) (hkf : KeepsFp σ X f)
    {Pc : List (ValueHOL 64) → State σ → Gam → Prop} {Bf : Nat}
    (hcc : CondCost σ X guestC H f sg Pc Bf)
    (hAc : ∀ Γ1 vs, evs u0 args = some vs → ∀ callee, Pc vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hsub : ∀ g, g ∈ sg.gw → g ∈ gw) (hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw) (hgJ : JrOut sg.gw)
    (hu : KG H gw Γ0 s0 p0 fs e Bs d u0)
    (hA : ∀ Γ1 p1, ptrsOf u0 = some p1 → G guestC H Γ1 u0 → ChainL guestC tEV tCK Γ1 u0 fs →
      ChainE GP GR Γ1 u0 fs → (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ∀ vs,
      evs u0 args = some vs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ Γ1 vs callee a, G guestC H Γ1 (callEntryStateHOLFinite u0 callee) →
      ProtCell guestC Γ1 a → PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK [] vs (callEntryStateHOLFinite u0 callee) Γ1 a) :
    HC σ X (fun t => t = u0) (callD f args) (PS (KG H gw Γ0 s0 p0 fs e Bs d) u0.locals) (1 + Bf + 0) := by
  have hFr := hD.fc
  have hH := hFr.hooks
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, hB, h16, h232⟩ := hu
  refine hc_kgCallD hFr hfs hspec hkf hcc hsub hgwE hgJ (ks := []) (by simp) (by simp) (by simp)
    hrun hch hE hJ (hA Γ1 p1 hrun.2.1 hrun.2.2.2.2.2.1 hch hE hB) (hAc Γ1)
    (fun vs callee a hp hw => hpw Γ1 vs callee a ((G_locFree hH u0 _ _).mpr hrun.2.2.2.2.2.1) hp hw)
    (Or.inl (by simp)) (Or.inl (by simp)) (kg_locF hH) ?_
  intro Γ2 p2 st hrun2 hch2 hE2 hΦ2 hJ2 hbuf hkE
  exact ⟨hJ2, Γ2, p2, hrun2, hch2, hE2, by omega, fun b hb => hbuf _ _ (hB b hb),
    (hkE 2 (by simp [evProtSlots]) (by simp)).trans h16,
    (hkE 29 (by simp [evProtSlots]) (by simp)).trans h232⟩

/-- **A `ks = []` declaring call from a `KG` state.** -/
theorem hc_kgDC0 {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ}
    (hspec : SumSpecA σ X guestC H f sg Pre PW Q) (hkf : KeepsFp σ X f)
    {Pc : List (ValueHOL 64) → State σ → Gam → Prop} {Bf : Nat}
    (hcc : CondCost σ X guestC H f sg Pc Bf)
    (hAc : ∀ Γ1 vs, evs u0 args = some vs → ∀ callee, Pc vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hsub : ∀ g, g ∈ sg.gw → g ∈ gw) (hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw) (hgJ : JrOut sg.gw)
    (hu : KG H gw Γ0 s0 p0 fs e Bs d u0)
    (hA : ∀ Γ1 p1, ptrsOf u0 = some p1 → G guestC H Γ1 u0 → ChainL guestC tEV tCK Γ1 u0 fs →
      ChainE GP GR Γ1 u0 fs → (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ∀ vs,
      evs u0 args = some vs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ Γ1 vs callee a, G guestC H Γ1 (callEntryStateHOLFinite u0 callee) →
      ProtCell guestC Γ1 a → PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK [] vs (callEntryStateHOLFinite u0 callee) Γ1 a)
    {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64}
    {Bk : Nat}
    (hk : ∀ v (st : State σ), KG H gw Γ0 s0 p0 fs e Bs d st →
      HC σ X (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k
        (QB H gw Γ0 s0 p0) Bk) :
    HC σ X (fun t => t = u0) (.decCall rn sh f args k) (QB H gw Γ0 s0 p0) (1 + Bf + Bk) := by
  have hFr := hD.fc
  have hH := hFr.hooks
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, hB, h16, h232⟩ := hu
  refine hc_kgDecCall hFr hfs hspec hkf hcc hsub hgwE hgJ (ks := []) (by simp) (by simp) (by simp)
    hrun hch hE hJ (hA Γ1 p1 hrun.2.1 hrun.2.2.2.2.2.1 hch hE hB) (hAc Γ1)
    (fun vs callee a hp hw => hpw Γ1 vs callee a ((G_locFree hH u0 _ _).mpr hrun.2.2.2.2.2.1) hp hw)
    (Or.inl (by simp)) (Or.inl (by simp)) (kg_locF hH) ?_
    (fun v st hst => hc_conseq (hk v st hst) (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _))
    (fun ro t _ h => qb_of_kf fun r hr hna => kf_of_kg (h r hr hna))
  intro Γ2 p2 st hrun2 hch2 hE2 hΦ2 hJ2 hbuf hkE
  exact ⟨hJ2, Γ2, p2, hrun2, hch2, hE2, by omega, fun b hb => hbuf _ _ (hB b hb),
    (hkE 2 (by simp [evProtSlots]) (by simp)).trans h16,
    (hkE 29 (by simp [evProtSlots]) (by simp)).trans h232⟩

end

section
variable {H : Hooks σ} (hD : DrvCfg guestC H tEV tCK) (hFo : FoldOK σ X guestC H)
  (hK : Shards.GuestHooks H) (hMH : ∀ Γ (s : State σ) o, o.ty = tMSGs → H.wf Γ s o)
  {M : Nat} {gwS gw : List MlS} (hKc : GcrCallees σ X H M gwS) {Binc Bsc : Nat}
  (hCc : GcrCosts σ X H M gwS Binc Bsc)
  (hgS : ∀ g, g ∈ (sgSC gwS).gw → g ∈ gw)
  {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
  (hfs : fs = (e, c) :: rest)
variable [Fact (ChainOf s0 fs)]
include hD hFo hK hMH hKc hCc hgS hfs

omit hFo hK hMH in
/-- `increment_nonce(sender_address)` from a `KG` state. -/
theorem hc_inc {sa ca : BitVec 64} {d : Nat} {u0 : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e [sa, ca] d u0)
    (lsa : u0.locals.lookup (nm "sender_address") = some (.val (.word sa))) :
    HC σ X (fun t => t = u0) (callD (nm "increment_nonce") [lv (nm "sender_address")])
      (PS (KG H gw Γ0 s0 p0 fs e [sa, ca] d) u0.locals) (1 + Binc + 0) := by
  refine hc_kgC0 hD hfs hKc.inc hKc.incF hCc.inc (fun _ _ _ _ => jrNZ_congr rfl hu.1) (fun g h => by
    simp only [List.mem_singleton] at h; subst h; exact gJn_gw hKc hgS) (by decide)
    (by decide) hu ?_ (fun _ _ _ _ _ _ h => h)
  intro Γ1 p1 _ _ _ _ hB vs hvs
  rw [evs_lv1 lsa hvs]
  exact ⟨argsOK_b20 (hB sa (by simp)), fun _ => jrNZ_congr rfl hu.1⟩

omit hFo hK hMH hgS hKc hCc in
/-- An account function `f(contract_address)` (table entry, `sgB20`, `tblCaps`). -/
theorem hc_acctC {f : MlS} (hf : CSumm σ X guestC H f sgB20 tblCaps) (hfF : KeepsFp σ X f)
    {Bf : Nat} (hcf : CalleeCost σ X f Bf)
    {Bs : List (BitVec 64)} {b : BitVec 64} (hb : b ∈ Bs) {x : MlS} {d : Nat} {u0 : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e Bs d u0)
    (lx : u0.locals.lookup x = some (.val (.word b))) :
    HC σ X (fun t => t = u0) (callD f [lv x]) (PS (KG H gw Γ0 s0 p0 fs e Bs d) u0.locals) (1 + Bf + 0) := by
  refine hc_kgC0 hD hfs hf hfF (Pc := fun _ _ _ => True) (Inv.calleeCostP_of_calleeCost hcf) (fun _ _ _ _ => trivial) (by simp [sgB20]) (by decide) (by decide) hu ?_
    (fun _ _ _ _ hG _ hw => tblCaps_pw hG hw)
  intro Γ1 p1 _ _ _ _ hB vs hvs
  rw [evs_lv1 lx hvs]
  exact ⟨argsOK_b20 (hB b hb), fun _ => tblCaps_req⟩

omit hD hFo hK hMH hKc hCc hgS hfs in
private theorem gaCaps_reqOK {s : State σ} {Γ : Gam} : ReqOK M6.GetAcctG.gaCaps s Γ := by
  intro c hc hne
  simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    exact (hne rfl).elim

omit hFo hK hMH hgS hKc hCc in
/-- `var rn = f(x)` for an account function priced conditionally under `G`. -/
theorem hc_acctDC_G {f : MlS} (hf : CSumm σ X guestC H f sgB20 tblCaps) (hfF : KeepsFp σ X f)
    {Bf : Nat} (hcf : CondCost σ X guestC H f M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) Bf)
    {Bs : List (BitVec 64)} {b : BitVec 64} (hb : b ∈ Bs) {x : MlS} {d : Nat} {u0 : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e Bs d u0)
    (lx : u0.locals.lookup x = some (.val (.word b))) {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64}
    {Bk : Nat}
    (hk : ∀ v (st : State σ), KG H gw Γ0 s0 p0 fs e Bs d st →
      HC σ X (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k
        (QB H gw Γ0 s0 p0) Bk) :
    HC σ X (fun t => t = u0) (.decCall rn sh f [lv x] k) (QB H gw Γ0 s0 p0) (1 + Bf + Bk) := by
  have hcf' : CondCost σ X guestC H f sgB20 (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) Bf := hcf
  refine hc_kgDC0 hD hfs hf hfF hcf' (fun _ _ _ _ => gaCaps_reqOK) (by simp [sgB20]) (by decide) (by decide) hu ?_
    (fun _ _ _ _ hG _ hw => tblCaps_pw hG hw) hk
  intro Γ1 p1 _ _ _ _ hB vs hvs
  rw [evs_lv1 lx hvs]
  exact ⟨argsOK_b20 (hB b hb), fun _ => tblCaps_req⟩

omit hFo hK hMH hgS hKc hCc in
/-- `var rn = f(x)` for an account function. -/
theorem hc_acctDC {f : MlS} (hf : CSumm σ X guestC H f sgB20 tblCaps) (hfF : KeepsFp σ X f)
    {Bf : Nat} (hcf : CalleeCost σ X f Bf)
    {Bs : List (BitVec 64)} {b : BitVec 64} (hb : b ∈ Bs) {x : MlS} {d : Nat} {u0 : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e Bs d u0)
    (lx : u0.locals.lookup x = some (.val (.word b))) {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64}
    {Bk : Nat}
    (hk : ∀ v (st : State σ), KG H gw Γ0 s0 p0 fs e Bs d st →
      HC σ X (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k
        (QB H gw Γ0 s0 p0) Bk) :
    HC σ X (fun t => t = u0) (.decCall rn sh f [lv x] k) (QB H gw Γ0 s0 p0) (1 + Bf + Bk) := by
  refine hc_kgDC0 hD hfs hf hfF (Pc := fun _ _ _ => True) (Inv.calleeCostP_of_calleeCost hcf) (fun _ _ _ _ => trivial) (by simp [sgB20]) (by decide) (by decide) hu ?_
    (fun _ _ _ _ hG _ hw => tblCaps_pw hG hw) hk
  intro Γ1 p1 _ _ _ _ hB vs hvs
  rw [evs_lv1 lx hvs]
  exact ⟨argsOK_b20 (hB b hb), fun _ => tblCaps_req⟩

/-- **From `var reservoir`** (`gcrTail`). -/
theorem hc_tail {sa ca cg mz nac : BitVec 64} {u : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e [sa, ca] cg.toNat u)
    (lsa : u.locals.lookup (nm "sender_address") = some (.val (.word sa)))
    (lca : u.locals.lookup (nm "contract_address") = some (.val (.word ca)))
    (lcg : u.locals.lookup (nm "create_gas") = some (.val (.word cg)))
    (lmz : u.locals.lookup (nm "msize") = some (.val (.word mz)))
    (lnac : u.locals.lookup (nm "new_account_charged") = some (.val (.word nac)))
    (hmz : mz.toNat ≤ 131072)
    (hsp0 : (fld s0.memory e evSp).toNat < (fld s0.memory e evStackCap).toNat)
    (hΦM : Phi s0 + 2 ≤ M) :
    HC σ X (fun t => t = u) gcrTail (QB H gw Γ0 s0 p0) (bTailG Binc Bsc) := by
  unfold bTailG
  have hFr := hD.fc
  have hH := hFr.hooks
  unfold gcrTail
  refine hc_dec fun s _ hs vr _ _ => ?_
  subst hs
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  set u1 := setVarHOLFinite (nm "reservoir") vr s with hu1d
  have hu1 : KG H gw Γ0 s0 p0 fs e [sa, ca] cg.toNat u1 := kg_locF hH _ _ hu
  have L1 : ∀ x, x ≠ nm "reservoir" → u1.locals.lookup x = s.locals.lookup x :=
    fun x hx => lk_set_ne _ _ (Ne.symm hx)
  refine hc_seq (R := fun ro t => ro = none ∧ KG H gw Γ0 s0 p0 fs e [sa, ca] cg.toNat t ∧
      t.locals = u1.locals)
    (hc_cost (gcr_stOther hFr hfs (k := 72) (Or.inl rfl) hu1 fun v hv => ⟨0, by rw [ev_cw] at hv; cases hv; rfl⟩) (hCc.W (B := 0) (by decide_cbv)))
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hc_pt fun u2 h2 => ?_
  obtain ⟨-, hu2, hl2⟩ := h2
  have L2 : ∀ x, x ≠ nm "reservoir" → u2.locals.lookup x = s.locals.lookup x :=
    fun x hx => by rw [hl2]; exact L1 x hx
  refine hc_seq (R := PS (KG H gw Γ0 s0 p0 fs e [sa, ca] cg.toNat) u2.locals)
    (hc_inc hD hKc hCc hgS hfs hu2 ((L2 _ (by decide)).trans lsa))
    (fun _ _ _ hr _ h => qb_of_ps hr h) ?_
  refine hc_pt fun u3 h => ?_
  rcases h with ⟨-, hu3, hl3⟩ | ⟨h0, -⟩
  swap; · exact absurd rfl h0
  have L3 : ∀ x, x ≠ nm "reservoir" → u3.locals.lookup x = s.locals.lookup x :=
    fun x hx => by rw [hl3]; exact L2 x hx
  exact hc_marks hD hFo hK hMH hKc.sc hCc.sc (hCc.F (B := 9663676434) (by decide_cbv)) (hCc.F (B := 0) (by decide_cbv)) (hCc.F (B := 0) (by decide_cbv)) (hCc.W (B := 0) (by decide_cbv)) hgS hfs hu3 ((L3 _ (by decide)).trans lsa)
    ((L3 _ (by decide)).trans lca) ((L3 _ (by decide)).trans lcg) ((L3 _ (by decide)).trans lmz)
    ((L3 _ (by decide)).trans lnac) hmz hsp0 hΦM

omit hK hMH in
/-- **The undeployable branch** (`gcrUndep`): it always ends with `return 0` (or abnormally). -/
theorem hc_undep {sa ca : BitVec 64} {d : Nat} {u : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e [sa, ca] d u)
    (lsa : u.locals.lookup (nm "sender_address") = some (.val (.word sa))) :
    HC σ X (fun t => t = u) gcrUndep (fun ro t => ro ≠ none ∧ QB H gw Γ0 s0 p0 ro t) (bUndepG Binc) := by
  unfold bUndepG
  have hFr := hD.fc
  have hH := hFr.hooks
  unfold gcrUndep
  refine hc_seq (R := PS (KG H gw Γ0 s0 p0 fs e [sa, ca] d) u.locals)
    (hc_inc hD hKc hCc hgS hfs hu lsa) (fun _ _ _ hr _ h => ⟨hr, qb_of_ps hr h⟩) ?_
  refine hc_pt fun u1 h => ?_
  rcases h with ⟨-, hu1, hl1⟩ | ⟨h0, -⟩
  swap; · exact absurd rfl h0
  refine hc_seq (R := fun ro t => ro = none ∧ KG H gw Γ0 s0 p0 fs e [sa, ca] d t ∧
      t.locals = u1.locals)
    (hc_cost (gcr_stOther hFr hfs (k := 184) (Or.inr rfl) hu1 fun v hv => ev_op_word hv) (hCc.W (B := 0) (by decide_cbv)))
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hc_pt fun u2 h2 => ?_
  obtain ⟨-, hu2, hl2⟩ := h2
  refine hc_seq (R := PS (KG H gw Γ0 s0 p0 fs e [sa, ca] d) u2.locals) ?_
    (fun _ _ _ hr _ h => ⟨hr, qb_of_ps hr h⟩) ?_
  · refine hc_ite ?_ ?_
    · exact hc_pre (hc_cost (gcr_credit hFr hfs hFo.hX hu2) (hCc.W (B := 2) (by decide_cbv))) fun _ _ h => h.1
    · exact hc_skip fun _ _ h => by rw [h.1]; exact Or.inl ⟨rfl, hu2, rfl⟩
  · refine hc_pt fun u3 h => ?_
    rcases h with ⟨-, hu3, -⟩ | ⟨h0, -⟩
    swap; · exact absurd rfl h0
    exact hc_conseq (hc_cost (gcr_push0 hFr hfs hKc.sp hKc.spF hu3) (hCc.W (B := 9663676434) (by decide_cbv))) (fun _ _ h => h)
      (fun _ _ _ _ h => ⟨h.1, qb_of_kf h.2⟩)

/-- **From `var gl`** (`gcrGas`). -/
theorem hc_gas {sa ca mz nac : BitVec 64} {u : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u)
    (lsa : u.locals.lookup (nm "sender_address") = some (.val (.word sa)))
    (lca : u.locals.lookup (nm "contract_address") = some (.val (.word ca)))
    (lmz : u.locals.lookup (nm "msize") = some (.val (.word mz)))
    (lnac : u.locals.lookup (nm "new_account_charged") = some (.val (.word nac)))
    (hmz : mz.toNat ≤ 131072)
    (hsp0 : (fld s0.memory e evSp).toNat < (fld s0.memory e evStackCap).toNat)
    (hΦM : Phi s0 + 2 ≤ M) :
    HC σ X (fun t => t = u) gcrGas (QB H gw Γ0 s0 p0) (bGasG Binc Bsc) := by
  unfold bGasG
  have hFr := hD.fc
  have hH := hFr.hooks
  obtain ⟨he, -⟩ := kg_head hfs hu
  unfold gcrGas
  refine hc_dec fun s _ hs vgl hvgl _ => ?_
  subst hs
  obtain ⟨rfl, -⟩ := ev_gLoad_eq he hvgl
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  have lgl1 : (setVarHOLFinite (nm "gl") (.val (.word (fld s.memory e 64))) s).locals.lookup (nm "gl") =
      some (.val (.word (fld s.memory e 64))) := lk_set_self _ _ _
  refine hc_dec fun s1 _ hs1 vcg hvcg _ => ?_
  rw [hs1] at hvcg ⊢
  obtain ⟨y, z, hy, hz, rfl⟩ := ev_op_sub_inv hvcg
  rw [ev_lv_eq lgl1, Option.some.injEq] at hy
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hy
  subst hy
  rw [ev_shift (ev_lv_eq lgl1) (ev_cw _ 6)] at hz
  have hz' : z = fld s.memory e 64 >>> (6 : Nat) := by
    simp [Flapjack.wordShiftHOL] at hz
    exact hz.symm
  subst hz'
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  set gl := fld s.memory e 64 with hgl
  set cg := gl - (gl >>> (6 : Nat)) with hcgd
  have hcg : cg ≤ gl := by
    have h1 : (gl >>> (6 : Nat)).toNat ≤ gl.toNat := by
      rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]; exact Nat.div_le_self _ _
    have h2 : gl >>> (6 : Nat) ≤ gl := by rw [BitVec.le_def]; exact h1
    rw [BitVec.le_def, hcgd, BitVec.toNat_sub_of_le h2]
    omega
  set u2 := setVarHOLFinite (nm "create_gas") (.val (.word cg))
    (setVarHOLFinite (nm "gl") (.val (.word gl)) s) with hu2d
  have hu2 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u2 := kg_locF hH _ _ (kg_locF hH _ _ hu)
  have L2 : ∀ x, x ≠ nm "create_gas" → x ≠ nm "gl" → u2.locals.lookup x = s.locals.lookup x := by
    intro x h1 h2
    show (setVarHOLFinite _ _ _).locals.lookup x = _
    rw [lk_set_ne _ _ (Ne.symm h1)]
    exact lk_set_ne _ _ (Ne.symm h2)
  have lgl2 : u2.locals.lookup (nm "gl") = some (.val (.word (fld u2.memory e 64))) := by
    show (setVarHOLFinite _ _ _).locals.lookup _ = _
    rw [lk_set_ne _ _ (by decide)]; exact lgl1
  have lcg2 : u2.locals.lookup (nm "create_gas") = some (.val (.word cg)) := lk_set_self _ _ _
  refine hc_pre (P := fun t => t = u2) ?_ (fun _ _ h => h)
  refine hc_seq (R := fun ro t => ro = none ∧ KG H gw Γ0 s0 p0 fs e [sa, ca] (0 + cg.toNat) t ∧
      t.locals = u2.locals) (hc_cost (gcr_st64 hFr hfs hu2 lgl2 lcg2 hcg) (hCc.W (B := 0) (by decide_cbv))) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hc_pt fun u3 h3 => ?_
  obtain ⟨-, hu3, hl3⟩ := h3
  rw [Nat.zero_add] at hu3
  have L3 : ∀ x, x ≠ nm "create_gas" → x ≠ nm "gl" → u3.locals.lookup x = s.locals.lookup x :=
    fun x h1 h2 => by rw [hl3]; exact L2 x h1 h2
  refine hc_acctDC_G hD hfs hKc.dep hKc.depF hCc.dep (b := ca) (by simp) hu3
    ((L3 _ (by decide) (by decide)).trans lca) fun v st hst => ?_
  set u4 := setVarHOLFinite (nm "deployable") v { st with locals := u3.locals } with hu4d
  have L4 : ∀ x, x ≠ nm "deployable" → u4.locals.lookup x = u3.locals.lookup x :=
    fun x hx => lk_sv (Ne.symm hx) _ _ _
  have hu4 : KG H gw Γ0 s0 p0 fs e [sa, ca] cg.toNat u4 := kg_locF hH _ _ (kg_locF hH _ _ hst)
  refine hc_seq (R := fun ro t => (ro = none ∧ t = u4) ∨ (ro ≠ none ∧ QB H gw Γ0 s0 p0 ro t))
    ?_ (fun _ _ _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · refine hc_ite ?_ ?_
    · refine hc_conseq (hc_undep hD hFo hKc hCc hgS hfs hu4 ?_) (fun _ _ h => h.1)
        (fun _ _ _ _ h => Or.inr h)
      rw [L4 _ (by decide), L3 _ (by decide) (by decide)]; exact lsa
    · exact hc_skip fun _ _ h => Or.inl ⟨rfl, h.1⟩
  · refine hc_pt fun u5 h => ?_
    rcases h with ⟨-, rfl⟩ | ⟨h0, -⟩
    swap; · exact absurd rfl h0
    refine hc_tail hD hFo hK hMH hKc hCc hgS hfs (nac := nac) hu4 ?_ ?_ ?_ ?_ ?_ hmz hsp0 hΦM
    · rw [L4 _ (by decide), L3 _ (by decide) (by decide)]; exact lsa
    · rw [L4 _ (by decide), L3 _ (by decide) (by decide)]; exact lca
    · rw [L4 _ (by decide), hl3]; exact lcg2
    · rw [L4 _ (by decide), L3 _ (by decide) (by decide)]; exact lmz
    · rw [L4 _ (by decide), L3 _ (by decide) (by decide)]; exact lnac

/-- **From `warm_address`** (`gcrAlive`). -/
theorem hc_alive {sa ca mz : BitVec 64} {u : State σ}
    (hu : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u)
    (lsa : u.locals.lookup (nm "sender_address") = some (.val (.word sa)))
    (lca : u.locals.lookup (nm "contract_address") = some (.val (.word ca)))
    (lmz : u.locals.lookup (nm "msize") = some (.val (.word mz)))
    (hmz : mz.toNat ≤ 131072)
    (hsp0 : (fld s0.memory e evSp).toNat < (fld s0.memory e evStackCap).toNat)
    (hΦM : Phi s0 + 2 ≤ M) :
    HC σ X (fun t => t = u) gcrAlive (QB H gw Γ0 s0 p0) (bAliveG Binc Bsc) := by
  unfold bAliveG
  have hFr := hD.fc
  have hH := hFr.hooks
  unfold gcrAlive
  refine hc_seq (R := PS (KG H gw Γ0 s0 p0 fs e [sa, ca] 0) u.locals)
    (hc_acctC hD hfs hKc.wa hKc.waF (hCc.F (B := 180388626655) (by decide_cbv)) (b := ca) (by simp) hu lca)
    (fun _ _ _ hr _ h => qb_of_ps hr h) ?_
  refine hc_pt fun u1 h => ?_
  rcases h with ⟨-, hu1, hl1⟩ | ⟨h0, -⟩
  swap; · exact absurd rfl h0
  refine hc_acctDC_G hD hfs hKc.al hKc.alF hCc.al (b := ca) (by simp) hu1 (by rw [hl1]; exact lca)
    fun v st hst => ?_
  refine hc_dec fun s _ hs vn hvn _ => ?_
  rw [hs] at hvn ⊢
  rw [ev_cw, Option.some.injEq] at hvn
  subst hvn
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  set u2 := setVarHOLFinite (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "alive") v { st with locals := u1.locals }) with hu2d
  have hu2 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u2 :=
    kg_locF hH _ _ (kg_locF hH _ _ (kg_locF hH _ _ hst))
  have L2 : ∀ x, x ≠ nm "new_account_charged" → x ≠ nm "alive" →
      u2.locals.lookup x = u.locals.lookup x := by
    intro x h1 h2
    show (setVarHOLFinite _ _ _).locals.lookup x = _
    rw [lk_set_ne _ _ (Ne.symm h1), lk_sv (Ne.symm h2), hl1]
  refine hc_pre (P := fun t => t = u2) ?_ (fun _ _ h => h)
  -- `if alive == 0 { new_account_charged = 1; charge_state_gas(183600); }`
  let RC : Option (PanSemResultExact 64) → State σ → Prop := fun ro t =>
    (ro = none ∧ KG H gw Γ0 s0 p0 fs e [sa, ca] 0 t ∧
      (∃ nac : BitVec 64, t.locals.lookup (nm "new_account_charged") = some (.val (.word nac))) ∧
      ∀ x, x ≠ nm "new_account_charged" → x ≠ nm "alive" → t.locals.lookup x = u.locals.lookup x) ∨
    (ro ≠ none ∧ QB H gw Γ0 s0 p0 ro t)
  refine hc_seq (R := RC) ?_
    (fun _ _ _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · unfold gcrCharge
    refine hc_ite ?_ ?_
    · refine hc_pre (P := fun t => t = u2) ?_ fun _ _ h => h.1
      refine hc_seq (R := fun ro t => ro = none ∧
          t = setVarHOLFinite (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 1))) u2)
        ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hc_cost (hoareG_assign fun s _ hs v1 hv1 _ => ?_) (hCc.W (B := 0) (by decide_cbv))
        rw [hs, ev_cw, Option.some.injEq] at *
        subst hv1
        exact ⟨rfl, by rw [hs]⟩
      · refine hc_pt fun u3 ⟨_, hu3⟩ => ?_
        subst hu3
        have hk3 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0
            (setVarHOLFinite (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 1))) u2) :=
          kg_locF hH _ _ hu2
        refine hc_conseq (hc_cost (gcr_csg hFr hfs hFo.hX hk3) (hCc.W (B := 2) (by decide_cbv))) (fun _ _ h => h) fun r t _ _ h => ?_
        rcases h with ⟨h0, hk, hl⟩ | ⟨h0, h⟩
        · refine Or.inl ⟨h0, hk, ⟨BitVec.ofNat 64 1, by rw [hl]; exact lk_set_self _ _ _⟩,
            fun x h1 h2 => ?_⟩
          rw [hl]
          show (setVarHOLFinite _ _ _).locals.lookup x = _
          rw [lk_set_ne _ _ (Ne.symm h1)]
          exact L2 x h1 h2
        · exact Or.inr ⟨h0, qb_of_kf fun r' hr' hna => kf_of_kg (h r' hr' hna)⟩
    · exact hc_skip fun _ _ h => by
        rw [h.1]
        exact Or.inl ⟨rfl, hu2, ⟨BitVec.ofNat 64 0, lk_set_self _ _ _⟩, L2⟩
  · refine hc_pt fun u3 h => ?_
    rcases h with ⟨-, hu3, ⟨nac, lnac⟩, L3⟩ | ⟨h0, -⟩
    swap; · exact absurd rfl h0
    exact hc_gas hD hFo hK hMH hKc hCc hgS hfs hu3 ((L3 _ (by decide) (by decide)).trans lsa)
      ((L3 _ (by decide) (by decide)).trans lca) ((L3 _ (by decide) (by decide)).trans lmz) lnac hmz
      hsp0 hΦM

/-- **From `var sender_address`** (`gcrAcct`). -/
theorem hc_acct {ca mz : BitVec 64} {u : State σ} (hu : KG H gw Γ0 s0 p0 fs e [ca] 0 u)
    (lmsg : u.locals.lookup (nm "msg") = some (.val (.word (fld u.memory e 112))))
    (lca : u.locals.lookup (nm "contract_address") = some (.val (.word ca)))
    (lmz : u.locals.lookup (nm "msize") = some (.val (.word mz)))
    (hmz : mz.toNat ≤ 131072)
    (hsp0 : (fld s0.memory e evSp).toNat < (fld s0.memory e evStackCap).toNat)
    (hΦM : Phi s0 + 2 ≤ M) :
    HC σ X (fun t => t = u) gcrAcct (QB H gw Γ0 s0 p0) (bAcctG Binc Bsc) := by
  unfold bAcctG
  have hFr := hD.fc
  have hH := hFr.hooks
  unfold gcrAcct
  refine hc_dec fun s _ hs vsa hvsa _ => ?_
  rw [hs] at hvsa ⊢
  rw [ev_lLoad_eq lmsg hvsa]
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  set sa := fld u.memory (fld u.memory e 112) 32 with hsad
  set u1 := setVarHOLFinite (nm "sender_address") (.val (.word sa)) u with hu1d
  have hu1 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u1 := by
    obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, hB, h16, h232⟩ := kg_locF hH _ u1.locals hu
    refine ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, fun b hb => ?_, h16, h232⟩
    simp only [List.mem_cons, List.mem_nil_iff, or_false] at hb
    rcases hb with rfl | rfl
    · obtain ⟨-, hBm, -, -⟩ := hE.1 p1 hrun.2.1 (e, c) (by rw [hfs]; exact List.mem_cons_self ..)
      exact hBm 32 (by simp [msgXOffs])
    · exact hB _ (by simp)
  have L1 : ∀ x, x ≠ nm "sender_address" → u1.locals.lookup x = u.locals.lookup x :=
    fun x hx => lk_set_ne _ _ (Ne.symm hx)
  have lsa1 : u1.locals.lookup (nm "sender_address") = some (.val (.word sa)) := lk_set_self _ _ _
  refine hc_pre (P := fun t => t = u1) ?_ (fun _ _ h => h)
  refine hc_acctDC_G hD hfs hKc.ga hKc.gaF hCc.ga (b := sa) (by simp) hu1 lsa1 fun v st hst => ?_
  have hu2 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0
      (setVarHOLFinite (nm "sender") v { st with locals := u1.locals }) :=
    kg_locF hH _ _ (kg_locF hH _ _ hst)
  refine hc_kgDC0 hD hfs hKc.ult hKc.ultF (Pc := fun _ _ _ => True) (Inv.calleeCostP_of_calleeCost (hCc.F (B := 0) (by decide_cbv))) (fun _ _ _ _ => trivial) (by simp [sgP]) (by decide) (by decide) hu2 ?_
    (fun _ _ _ _ _ _ hw => absurd hw capPW_nil) fun v2 st2 hst2 => ?_
  · intro _ _ _ _ _ _ _ vs hvs
    exact ⟨argsOK_any (sgP_any 2) (by rw [evs_len hvs]; rfl), fun _ => reqOK_nil⟩
  set u3 := setVarHOLFinite (nm "insufficient") v2 { st2 with locals :=
    (setVarHOLFinite (nm "sender") v { st with locals := u1.locals }).locals } with hu3d
  have hu3 : KG H gw Γ0 s0 p0 fs e [sa, ca] 0 u3 := kg_locF hH _ _ (kg_locF hH _ _ hst2)
  have L3 : ∀ x, x ≠ nm "insufficient" → x ≠ nm "sender" → u3.locals.lookup x = u1.locals.lookup x := by
    intro x h1 h2
    rw [lk_sv (Ne.symm h1)]
    exact lk_sv (Ne.symm h2) _ _ _
  refine hc_seq (R := fun ro t => (ro = none ∧ t = u3) ∨ (ro ≠ none ∧ QB H gw Γ0 s0 p0 ro t))
    ?_ (fun _ _ _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · refine hc_ite ?_ ?_
    · exact hc_conseq (hc_cost (gcr_push0 hFr hfs hKc.sp hKc.spF hu3) (hCc.W (B := 9663676434) (by decide_cbv))) (fun _ _ h => h.1)
        (fun _ _ _ _ h => Or.inr ⟨h.1, qb_of_kf h.2⟩)
    · exact hc_skip fun _ _ h => Or.inl ⟨rfl, h.1⟩
  · refine hc_pt fun u4 h => ?_
    rcases h with ⟨-, rfl⟩ | ⟨h0, -⟩
    swap; · exact absurd rfl h0
    refine hc_alive hD hFo hK hMH hKc hCc hgS hfs hu3 ?_ ?_ ?_ hmz hsp0 hΦM
    · rw [L3 _ (by decide) (by decide)]; exact lsa1
    · rw [L3 _ (by decide) (by decide), L1 _ (by decide)]; exact lca
    · rw [L3 _ (by decide) (by decide), L1 _ (by decide)]; exact lmz

/-- **The body.** -/
theorem hc_body {ca mz : BitVec 64} (hs0 : KG H gw Γ0 s0 p0 fs e [ca] 0 s0)
    (lca : s0.locals.lookup (nm "contract_address") = some (.val (.word ca)))
    (lmz : s0.locals.lookup (nm "msize") = some (.val (.word mz)))
    (hsp0 : (fld s0.memory e evSp).toNat < (fld s0.memory e evStackCap).toNat)
    (hΦM : Phi s0 + 2 ≤ M) :
    HC σ X (fun t => t = s0) gcrBody (QB H gw Γ0 s0 p0) (bBodyG Binc Bsc) := by
  unfold bBodyG
  have hFr := hD.fc
  have hH := hFr.hooks
  obtain ⟨he, -⟩ := kg_head hfs hs0
  unfold gcrBody
  refine hc_seq (R := fun ro t => (ro = none ∧ t = s0 ∧ mz.toNat ≤ 131072) ∨
      (ro ≠ none ∧ QB H gw Γ0 s0 p0 ro t)) ?_
    (fun _ _ _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · refine hc_ite ?_ ?_
    · refine hc_cost (hoareG_raise fun s _ h v _ => ?_) (hCc.W (B := 0) (by decide_cbv))
      rw [h.1]
      exact Or.inr ⟨by simp, qb_of_kf fun _ _ _ => kf_of_kg (kg_locF hH _ _ hs0)⟩
    · refine hc_skip fun s _ h => ?_
      obtain ⟨rfl, hc⟩ := h
      refine Or.inl ⟨rfl, rfl, ?_⟩
      rw [ev_cmp (ev_cw _ 131072) (ev_lv_eq lmz)] at hc
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hc
      split at hc
      · exact absurd hc (by decide)
      · rename_i hlt
        rw [lower_iff, BitVec.lt_def] at hlt
        simp only [BitVec.toNat_ofNat] at hlt
        omega
  refine hc_pt fun u h => ?_
  rcases h with ⟨-, hu0, hmz⟩ | ⟨h0, -⟩
  swap; · exact absurd rfl h0
  subst u
  refine hc_dec fun s _ hs vcd _ _ => ?_
  rw [hs]
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  refine hc_dec fun s' _ hs' vem _ _ => ?_
  rw [hs']
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  set u2 := setVarHOLFinite (nm "empty") vem (setVarHOLFinite (nm "call_data") vcd s0) with hu2d
  have hu2 : KG H gw Γ0 s0 p0 fs e [ca] 0 u2 := kg_locF hH _ _ (kg_locF hH _ _ hs0)
  have L2 : ∀ x, x ≠ nm "empty" → x ≠ nm "call_data" → u2.locals.lookup x = s0.locals.lookup x := by
    intro x h1 h2
    show (setVarHOLFinite _ _ _).locals.lookup x = _
    rw [lk_set_ne _ _ (Ne.symm h1)]
    exact lk_set_ne _ _ (Ne.symm h2)
  refine hc_pre (P := fun t => t = u2) ?_ (fun _ _ h => h)
  -- `set_retdata(empty, 0)`
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, hB, h16, h232⟩ := hu2
  obtain ⟨he2, -⟩ := kg_head hfs (kg_locF hH _ _ (kg_locF hH _ _ hs0) : KG H gw Γ0 s0 p0 fs e [ca] 0 u2)
  refine hc_seq (R := PS (KG H gw Γ0 s0 p0 fs e [ca] 0) u2.locals)
    (hc_kgCallD hFr hfs hKc.sd hKc.sdF (Pc := fun _ _ _ => True) (Inv.calleeCostP_of_calleeCost (hCc.F (B := 9663676433) (by decide_cbv))) (by simp [sgA]) (by decide) (by decide)
      (ks := [18, 19, 27]) (by decide) (by decide) (by decide) hrun hch hE hJ ?_ (fun _ _ _ => trivial)
      (fun _ _ _ _ h => h) (Or.inl (by decide)) (Or.inr fun vs callee r st Γ2 hq => hq.2 e he2)
      (kg_locF hH) ?_) (fun _ _ _ hr _ h => qb_of_ps hr h) ?_
  · intro vs hvs
    refine ⟨argsOK_any (sgA_any 2 []) (by rw [evs_len hvs]; rfl), fun callee => ?_⟩
    obtain ⟨o, ⟨ho, hot, hob⟩, hoe⟩ := evRun_of_chainL (hfs ▸ hch)
    exact ⟨o, ⟨ho, hot, hob⟩, by rw [hoe]; exact hch.retd (e, c) (by rw [hfs]; simp)⟩
  · intro Γ2 p2 st hrun2 hch2 hE2 hΦ2 hJ2 hbuf hkE
    exact ⟨hJ2, Γ2, p2, hrun2, hch2, hE2, by omega, fun b hb => hbuf _ _ (hB b hb),
      (hkE 2 (by simp [evProtSlots]) (by decide)).trans h16,
      (hkE 29 (by simp [evProtSlots]) (by decide)).trans h232⟩
  refine hc_pt fun u3 h => ?_
  rcases h with ⟨-, hu3, hl3⟩ | ⟨h0, -⟩
  swap; · exact absurd rfl h0
  obtain ⟨he3, -⟩ := kg_head hfs hu3
  refine hc_dec fun s _ hs vm hvm _ => ?_
  rw [hs] at hvm ⊢
  obtain ⟨rfl, -⟩ := ev_gLoad_eq he3 hvm
  refine hc_conseq (Q := QB H gw Γ0 s0 p0) ?_ (fun _ _ h => h) (fun _ _ _ _ h => qb_locF hH h _)
  have L4 : ∀ x, x ≠ nm "msg" → x ≠ nm "empty" → x ≠ nm "call_data" →
      (setVarHOLFinite (nm "msg") (.val (.word (fld u3.memory e 112))) u3).locals.lookup x =
        s0.locals.lookup x := by
    intro x h0 h1 h2
    rw [lk_set_ne _ _ (Ne.symm h0), hl3]
    exact L2 x h1 h2
  exact hc_acct hD hFo hK hMH hKc hCc hgS hfs (kg_locF hH _ _ hu3) (lk_set_self _ _ _)
    ((L4 _ (by decide) (by decide) (by decide)).trans lca)
    ((L4 _ (by decide) (by decide) (by decide)).trans lmz) hmz hsp0 hΦM

end

end InitECandidate.Solver.MemSafe.Frames
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_kgC0
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_kgDC0
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_inc
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_acctC
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_acctDC
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_tail
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_undep
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_gas
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_alive
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_acct
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_body
