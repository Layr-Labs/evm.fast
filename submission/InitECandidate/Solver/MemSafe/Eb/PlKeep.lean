import InitECandidate.Solver.MemSafe.Eb.Run

/-!
# `execute_block`: the payload record cells are kept (`PlKeep`)

`PlKeep Γ s t`: the `prot` cells of the `tTX`, `tPL`, `tSLA`, `tSI` objects of `Γ` keep their value (main folds these types
into `BKeep` / `blockTys` at merge; until then it is stated here in exactly this shape).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

abbrev tLOG : Nat := 80

def PlTys : List Nat := [tTX, tPL, tSLA, tSI, tLOG]

def PlKeep (Γ : Gam) (s t : State σ) : Prop :=
  ∀ o ∈ Γ, o.ty ∈ PlTys → ∀ k, o.HasSlot k → (guestC.ty o.ty).slot k = .prot →
    rd t.memory (o.cell k) = rd s.memory (o.cell k)

def PlCell (Γ : Gam) (a : BitVec 64) : Prop :=
  ∃ o ∈ Γ, o.ty ∈ PlTys ∧ ∃ k, o.HasSlot k ∧ (guestC.ty o.ty).slot k = .prot ∧ a = o.cell k

/-- A log record `x` in `Γ` below `h0`, with bounded `topics_n ≤ 2^20` and `data_n ≤ 2^30` (definitionally identical to `Ptx.RecOK`). -/
def LogRecOK (Γ : Gam) (m : Mem) (h0 : Nat) (x : BitVec 64) : Prop :=
  (heapBase ≤ x.toNat ∧ x.toNat + 40 ≤ h0 ∧ ∃ o ∈ Γ, o.base = x ∧ o.ty = tLOG ∧ 40 ≤ o.size) ∧
    ((rd m (x + BitVec.ofNat 64 16)).toNat ≤ 2 ^ 20 ∧ (rd m (x + BitVec.ofNat 64 32)).toNat ≤ 2 ^ 30)

/-- Every log record in the list `logs` satisfies `LogRecOK` below `h0` (definitionally identical to `Ptx.RecsBelow`). -/
def LogsRecsBelow (Γ : Gam) (m : Mem) (h0 : Nat) (logs : BitVec 64) : Prop :=
  ∀ i : Nat, i < (rd m (logs + 8)).toNat → LogRecOK Γ m h0 (rd m (rd m logs + BitVec.ofNat 64 (8 * i)))

/-- `bo[40]` (`BO_LOGS`) and `bo[72]` (`BO_RECEIPT_LOGS`) are distinct `tLSTh` objects of `Γ` with distinct
underlying arrays, and every log record currently in `bo[40]` is `LogRecOK` below `hp` (definitionally identical to `Ptx.BoLogsOK`). -/
def BoLogsOK (Γ : Gam) (m : Mem) (hp : Nat) (bo : BitVec 64) : Prop :=
  (∃ o ∈ Γ, o.base = bo ∧ o.ty = tBO) ∧
  (∃ lg ∈ Γ, lg.base = rd m (bo + BitVec.ofNat 64 40) ∧ lg.ty = tLSTh) ∧
  (∃ rl ∈ Γ, rl.base = rd m (bo + BitVec.ofNat 64 72) ∧ rl.ty = tLSTh) ∧
  LogsRecsBelow Γ m hp (rd m (bo + BitVec.ofNat 64 40)) ∧
  rd m (bo + BitVec.ofNat 64 40) ≠ rd m (bo + BitVec.ofNat 64 72) ∧
  rd m (rd m (bo + BitVec.ofNat 64 40)) ≠ rd m (rd m (bo + BitVec.ofNat 64 72))

/-- A call preserves `BoLogsOK` for `gword s (nm "bo") = some bo`. -/
def BoLogsStep (Γ : Gam) (p : Ptrs) (s : State σ) (Γ' : Gam) (p' : Ptrs) (t : State σ) : Prop :=
  ∀ bo, gword s (nm "bo") = some bo → BoLogsOK Γ s.memory p.hp bo → BoLogsOK Γ' t.memory p'.hp bo

theorem plCell_prot {Γ : Gam} {a : BitVec 64} (h : PlCell Γ a) : ProtCell guestC Γ a :=
  let ⟨o, ho, _, k, hk, hp, he⟩ := h; ⟨o, ho, k, hk, hp, he⟩

theorem plKeep_iff {Γ : Gam} {s t : State σ} : PlKeep Γ s t ↔ ∀ a, PlCell Γ a → rd t.memory a = rd s.memory a :=
  ⟨fun h a ⟨o, ho, ht, k, hk, hp, he⟩ => he ▸ h o ho ht k hk hp,
    fun h o ho ht k hk hp => h _ ⟨o, ho, ht, k, hk, hp, rfl⟩⟩

theorem plKeep_refl {Γ : Gam} {s : State σ} : PlKeep Γ s s := fun _ _ _ _ _ _ => rfl

theorem plKeep_of_sumCore' {H : Hooks σ} {sg : Sig} {PW : BitVec 64 → Prop}
    {Γ Γ' : Gam} {s t : State σ} {vs : List (ValueHOL 64)} {r : PanSemResultExact 64}
    {p p' : Ptrs} (hG : G guestC H Γ s) (hac : ∀ a, ArgCells sg.params vs a → ¬ ProtCell guestC Γ a)
    (hc : SumCore guestC H sg PW Γ s vs r t Γ' p p') (hPW : ∀ a, PW a → ¬ PlCell Γ a) :
    PlKeep Γ s t := by
  refine plKeep_iff.mpr fun a ha => ?_
  obtain ⟨q, hq, hord, hL, -⟩ := hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hc.1)
  have hmod := hc.2.2.2.2.2.2.1 a
  have hnr : ¬ (WCell guestC Γ a ∨ ArgCells sg.params vs a ∨ ¬ q.Allocated a.toNat ∨ PW a) := by
    rintro (⟨o, ho, k, hk, hpr, rfl⟩ | h1 | h2 | h3)
    · obtain ⟨o', ho', ht, k', hk', hp', he⟩ := ha
      obtain ⟨rfl, rfl⟩ := cell_inj hord hL ho ho' hk hk' he
      exact hpr hp'
    · exact hac _ h1 (plCell_prot ha)
    · exact h2 (prot_alloc hord hL (plCell_prot ha))
    · exact hPW _ h3 ha
  unfold rd
  rw [hmod hnr]

theorem plKeep_of_sumCore {H : Hooks σ} {sg : Sig} {PW : BitVec 64 → Prop}
    {Γ Γ' : Gam} {s t : State σ} {vs : List (ValueHOL 64)} {r : PanSemResultExact 64}
    {p p' : Ptrs} (hG : G guestC H Γ s) (hargs : ArgsOK guestC Γ p sg.params vs)
    (hc : SumCore guestC H sg PW Γ s vs r t Γ' p p') (hPW : ∀ a, PW a → ¬ PlCell Γ a) :
    PlKeep Γ s t := by
  obtain ⟨q, hq, hord, hL, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hc.1)
  exact plKeep_of_sumCore' hG (fun a ha => argCells_not_prot hord hL hargs ha) hc hPW

theorem hLogCell_prot {Γ : Gam} {a : BitVec 64} (h : HLogCell guestC Γ a) : ProtCell guestC Γ a :=
  let ⟨o, ho, _, k, hk, hp, he⟩ := h; ⟨o, ho, k, hk, hp, he⟩

theorem hLogKeep_iff {Γ : Gam} {s t : State σ} :
    HLogKeep guestC Γ s t ↔ ∀ a, HLogCell guestC Γ a → rd t.memory a = rd s.memory a :=
  ⟨fun h a ⟨o, ho, ht, k, hk, hp, he⟩ => he ▸ h o ho ht k hk hp,
    fun h o ho ht k hk hp => h _ ⟨o, ho, ht, k, hk, hp, rfl⟩⟩

theorem hLogKeep_of_sumCore {H : Hooks σ} {sg : Sig} {PW : BitVec 64 → Prop}
    {Γ Γ' : Gam} {s t : State σ} {vs : List (ValueHOL 64)} {r : PanSemResultExact 64}
    {p p' : Ptrs} (hG : G guestC H Γ s) (hargs : ArgsOK guestC Γ p sg.params vs)
    (hc : SumCore guestC H sg PW Γ s vs r t Γ' p p') (hPW : ∀ a, PW a → ¬ HLogCell guestC Γ a) :
    HLogKeep guestC Γ s t := by
  refine hLogKeep_iff.mpr fun a ha => ?_
  obtain ⟨q, hq, hord, hL, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hc.1)
  have hmod := hc.2.2.2.2.2.2.1 a
  have hnr : ¬ (WCell guestC Γ a ∨ ArgCells sg.params vs a ∨ ¬ q.Allocated a.toNat ∨ PW a) := by
    rintro (⟨o, ho, k, hk, hpr, rfl⟩ | h1 | h2 | h3)
    · obtain ⟨o', ho', ht, k', hk', hp', he⟩ := ha
      obtain ⟨rfl, rfl⟩ := cell_inj hord hL ho ho' hk hk' he
      exact hpr hp'
    · exact argCells_not_prot hord hL hargs h1 (hLogCell_prot ha)
    · exact h2 (prot_alloc hord hL (hLogCell_prot ha))
    · exact hPW _ h3 ha
  unfold rd
  rw [hmod hnr]

/-- `BoLogsOK` survives any step extending `Γ`, growing `hp`, and preserving `bo[40]`, `bo[72]`, `HLogKeep`, and `PlKeep`. -/
theorem boLogs_step_eb {Γ Γ' : Gam} {s t : State σ} {hp hp' : Nat} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hext : Ext Γ Γ') (hh : hp ≤ hp') (hBL : BoLogsOK Γ s.memory hp bo)
    (h40 : rd t.memory (bo + BitVec.ofNat 64 40) = rd s.memory (bo + BitVec.ofNat 64 40))
    (h72 : rd t.memory (bo + BitVec.ofNat 64 72) = rd s.memory (bo + BitVec.ofNat 64 72))
    (hpl : PlKeep Γ s t) (hhl : HLogKeep guestC Γ s t) :
    BoLogsOK Γ' t.memory hp' bo := by
  obtain ⟨q, hq, hord, hLay, -, -, hwf⟩ := id hG
  obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
  obtain ⟨ob', hob', hobb', hobt', -⟩ := hext ob hob
  obtain ⟨lg', hlg', hlgb', hlgt', -⟩ := hext lg hlg
  obtain ⟨rl', hrl', hrlb', hrlt', -⟩ := hext rl hrl
  have hlgSz : 24 ≤ lg.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay) hlg (by rw [hlgt]; decide)
  have hrlSz : 24 ≤ rl.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay) hrl (by rw [hrlt]; decide)
  have hL0 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 40)) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) := by
    have := hhl lg hlg (Or.inl hlgt) 0 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact Hooks.lst_prot tLSTh (by decide) 0)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hL1 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) := by
    have := hhl lg hlg (Or.inl hlgt) 1 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact Hooks.lst_prot tLSTh (by decide) 1)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hR0 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 72)) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
    have := hhl rl hrl (Or.inl hrlt) 0 (by unfold Obj.HasSlot; omega) (by rw [hrlt]; exact Hooks.lst_prot tLSTh (by decide) 0)
    unfold Obj.cell at this; simpa [hrlb] using this
  refine ⟨⟨ob', hob', hobb'.trans hobb, hobt'.trans hobt⟩,
    ⟨lg', hlg', hlgb'.trans (hlgb.trans h40.symm), hlgt'.trans hlgt⟩,
    ⟨rl', hrl', hrlb'.trans (hrlb.trans h72.symm), hrlt'.trans hrlt⟩, ?_, by rw [h40, h72]; exact hne1,
    by rw [h40, h72, hL0, hR0]; exact hne2⟩
  intro i hi
  rw [h40, hL1] at hi
  rw [h40, hL0]
  have hlt : lg.ty ∈ Hooks.lstTys := by rw [hlgt]; decide
  obtain ⟨-, -, -, hNC, -, x, hx, hxb, hxt, hxs⟩ := Hooks.lstHooks_guestR.get Γ s lg hlt (hwf.2 lg hlg)
  have hxAh : x.ty = tLSTAh := by
    rcases hxt with h | ⟨hs, -⟩
    · rw [h, hlgt]; rfl
    · rw [hlgt] at hs; exact absurd hs (by decide)
  have hlP : Hooks.lP s.memory lg = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) := by
    unfold Hooks.lP Obj.cell; rw [hlgb]; simp
  have hlN : Hooks.lN s.memory lg = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) := by
    unfold Hooks.lN Obj.cell; rw [hlgb]; rfl
  rw [hlP] at hxb
  rw [hlN] at hNC
  have hE8 : Hooks.lstE lg.ty = 8 := by rw [hlgt]; decide
  rw [hE8] at hxs
  have hslot : x.HasSlot i := by unfold Obj.HasSlot; omega
  have hxe : x.cell i = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i) := by
    unfold Obj.cell; rw [hxb]
  have hel := hhl x hx (Or.inr hxAh) i hslot (by rw [hxAh]; exact Hooks.lstA_prot (Or.inl rfl) i)
  rw [hxe] at hel
  rw [hel]
  obtain ⟨⟨h1, h2, o, ho, hb, ht, hsz⟩, h3, h4⟩ := hrb i hi
  obtain ⟨o', ho', hb', ht', hsz'⟩ := hext o ho
  have hplT : o.ty ∈ PlTys := by rw [ht]; decide
  have hk2 : rd t.memory (rd s.memory (rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 16) =
      rd s.memory (rd s.memory (rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 16) := by
    have := hpl o ho hplT 2 (by unfold Obj.HasSlot; omega) (by rw [ht]; rfl)
    unfold Obj.cell at this; rwa [hb] at this
  have hk4 : rd t.memory (rd s.memory (rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 32) =
      rd s.memory (rd s.memory (rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 32) := by
    have := hpl o ho hplT 4 (by unfold Obj.HasSlot; omega) (by rw [ht]; rfl)
    unfold Obj.cell at this; rwa [hb] at this
  exact ⟨⟨h1, le_trans h2 hh, o', ho', hb'.trans hb, ht'.trans ht, le_trans hsz hsz'⟩,
    by rw [hk2]; exact h3, by rw [hk4]; exact h4⟩

/-- Any step preserving all `BCell`, `PlKeep`, and `HLogKeep` satisfies `BoLogsStep`. -/
theorem boLogsStep_of_keep {Γ Γ' : Gam} {p p' : Ptrs} {s t : State σ}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p) (hext : Ext Γ Γ') (hh : p.hp ≤ p'.hp)
    (hbk : ∀ a, BCell guestC Γ a → rd t.memory a = rd s.memory a)
    (hpl : PlKeep Γ s t) (hhl : HLogKeep guestC Γ s t) :
    BoLogsStep Γ p s Γ' p' t := by
  intro bo _ hBL
  obtain ⟨q, hq, -, hLay, -⟩ := id hG
  obtain ⟨⟨ob, hob, hobb, hobt⟩, -⟩ := id hBL
  have hmin : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
  have h40 : BCell guestC Γ (bo + BitVec.ofNat 64 40) :=
    ⟨ob, hob, by rw [hobt]; simp [blockTys], 5, by unfold Obj.HasSlot; omega,
      by rw [hobt]; decide, by unfold Obj.cell; rw [hobb]⟩
  have h72 : BCell guestC Γ (bo + BitVec.ofNat 64 72) :=
    ⟨ob, hob, by rw [hobt]; simp [blockTys], 9, by unfold Obj.HasSlot; omega,
      by rw [hobt]; decide, by unfold Obj.cell; rw [hobb]⟩
  exact boLogs_step_eb hG hext hh hBL (hbk _ h40) (hbk _ h72) hpl hhl

/-- Any memory modification confined to block cells `Z` avoiding `bo + 40` and `bo + 72` preserves `BoLogsOK`. -/
theorem boLogs_of_mod_blk {Γ : Gam} {s t : State σ} {p : Ptrs} {bo : BitVec 64} {Z : BitVec 64 → Prop}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p) (hBL : BoLogsOK Γ s.memory p.hp bo)
    (hmod : ModifiesOnly Z s.memory t.memory) (hZ : ∀ a, Z a → BCell guestC Γ a)
    (hn40 : ¬ Z (bo + BitVec.ofNat 64 40)) (hn72 : ¬ Z (bo + BitVec.ofNat 64 72)) :
    BoLogsOK Γ t.memory p.hp bo := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hp)
  have hpl : PlKeep Γ s t := by
    refine plKeep_iff.mpr fun a ha => ?_
    unfold rd
    rw [hmod a fun hz => by
      obtain ⟨o, ho, hty, k, hk, -, rfl⟩ := ha
      obtain ⟨o', ho', hty', k', hk', -, he⟩ := hZ _ hz
      obtain ⟨rfl, -⟩ := cell_inj hord hLay ho ho' hk hk' he
      simp only [PlTys, blockTys, List.mem_cons, List.not_mem_nil, or_false] at hty hty'
      rcases hty with h | h | h | h | h <;> rcases hty' with h' | h' | h' <;> rw [h] at h' <;> exact absurd h' (by decide)]
  have hhl : HLogKeep guestC Γ s t := by
    refine hLogKeep_iff.mpr fun a ha => ?_
    unfold rd
    rw [hmod a fun hz => by
      obtain ⟨o, ho, hty, k, hk, -, rfl⟩ := ha
      obtain ⟨o', ho', hty', k', hk', -, he⟩ := hZ _ hz
      obtain ⟨rfl, -⟩ := cell_inj hord hLay ho ho' hk hk' he
      simp only [blockTys, List.mem_cons, List.not_mem_nil, or_false] at hty'
      rcases hty with h | h <;> rcases hty' with h' | h' | h' <;> rw [h] at h' <;> exact absurd h' (by decide)]
  exact boLogs_step_eb hG (fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩) le_rfl hBL
    (by unfold rd; rw [hmod _ hn40]) (by unfold rd; rw [hmod _ hn72]) hpl hhl

/-- Any memory modification preserving all cells in `InObj Γ` preserves `BoLogsOK`. -/
theorem boLogs_of_inObj_eq {Γ : Gam} {s t : State σ} {p : Ptrs} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p) (hBL : BoLogsOK Γ s.memory p.hp bo)
    (heq : ∀ y : BitVec 64, InObj Γ y.toNat → t.memory y = s.memory y) :
    BoLogsOK Γ t.memory p.hp bo := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hp)
  obtain ⟨⟨ob, hob, hobb, hobt⟩, -⟩ := id hBL
  have hmin : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
  have h40 : rd t.memory (bo + BitVec.ofNat 64 40) = rd s.memory (bo + BitVec.ofNat 64 40) := by
    have hc : bo + BitVec.ofNat 64 40 = ob.cell 5 := by unfold Obj.cell; rw [hobb]
    rw [hc]; unfold rd; rw [heq _ (cell_in hord hLay hob (by unfold Obj.HasSlot; omega))]
  have h72 : rd t.memory (bo + BitVec.ofNat 64 72) = rd s.memory (bo + BitVec.ofNat 64 72) := by
    have hc : bo + BitVec.ofNat 64 72 = ob.cell 9 := by unfold Obj.cell; rw [hobb]
    rw [hc]; unfold rd; rw [heq _ (cell_in hord hLay hob (by unfold Obj.HasSlot; omega))]
  exact boLogs_step_eb hG (fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩) le_rfl hBL h40 h72
    (fun o ho _ k hk _ => by unfold rd; rw [heq _ (cell_in hord hLay ho hk)])
    (fun o ho _ k hk _ => by unfold rd; rw [heq _ (cell_in hord hLay ho hk)])

end InitECandidate.Solver.MemSafe.Eb

#print axioms InitECandidate.Solver.MemSafe.Eb.plKeep_of_sumCore
