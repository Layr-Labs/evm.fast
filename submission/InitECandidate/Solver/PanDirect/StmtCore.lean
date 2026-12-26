import InitECandidate.Solver.PanDirect.ProgramCheck
import InitECandidate.Solver.PanDirect.ExpSound
import InitECandidate.Solver.PanDirect.FfiOps
import Flapjack.Pancake.Semantics.PanSem.EvaluateClock

/-!
# Statement Simulation Core Invariants & Memory Helpers (`StmtCore.lean`)

Provides:
- `TerminalExtOracle`: oracle assumption for `"halt"` and `"trap"` (`InitE.sourceOracle` satisfies it).
- `CallerStackPreserved` and `ShadowedMemPreserved`: frame-preservation invariants across statements.
- Slot arithmetic & disjointness helpers (`slotWord_addr_props`, `slot_byte_ne_of_off_ne`,
  `mem_write_active_slot_preserves`, `mem_write_new_slot_preserves`, `localEnvRel_restore_after_dec`).
- `compileExpList_correct`: expression-list evaluation onto the stack.
- `StmtPost`: unified postcondition for all 5 non-error/non-timeout Pancake statement outcomes.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Terminal `extCall` oracle assumption (`halt` and `trap`) -/

/-- An oracle whose `"halt"` and `"trap"` external calls always terminate (`.final`). -/
def TerminalExtOracle {σ : Type} (oracle : HolOracle σ) : Prop :=
  ∀ (name : MlS) (host : σ) (config bytes : List (BitVec 8)),
    (name = ofString "halt" ∨ name = ofString "trap") →
    ∃ outcome, oracle (.extCall name) host config bytes = .final outcome

theorem terminalExtOracle_sourceOracle : TerminalExtOracle InitE.sourceOracle := by
  intro name host c b h
  rcases h with rfl | rfl
  · exact ⟨.failed, InitE.halt_is_terminal host c b⟩
  · exact ⟨.failed, InitE.trap_is_terminal host c b⟩

theorem callFFIHOL_terminalExt {σ : Type} (io : HolFfiState σ)
    (hterm : TerminalExtOracle io.oracle) (name : MlS)
    (hname : name = ofString "halt" ∨ name = ofString "trap")
    (b1 b2 : List (BitVec 8)) :
    ∃ ev : HolFinalEvent, callFFIHOL io (.extCall name) b1 b2 = .final ev := by
  have hne : (HolFfiName.extCall name) ≠ HolFfiName.extCall (MlString.implode []) := by
    rcases hname with rfl | rfl <;> decide
  obtain ⟨out, hout⟩ := hterm name io.ffiState b1 b2 hname
  refine ⟨{ name := .extCall name, configuration := b1, bytes := b2, outcome := out }, ?_⟩
  unfold callFFIHOL
  rw [if_neg hne, hout]

/-! ## Caller-stack and shadowed-slot preservation invariants -/

/-- Caller's stack strictly above the current frame's parameters (`[fp + 16 + 8*aw, ramEnd)`)
is untouched between `mem1` and `mem2`. -/
def CallerStackPreserved (fp : BitVec 64) (aw : Nat)
    (mem1 mem2 : BitVec 64 → BitVec 8) : Prop :=
  ∀ a : BitVec 64, (fp.toNat + 16 + 8 * aw ≤ a.toNat ∧ a.toNat < ramEnd) → mem2 a = mem1 a

theorem callerStackPreserved_refl (fp : BitVec 64) (aw : Nat) (mem : BitVec 64 → BitVec 8) :
    CallerStackPreserved fp aw mem mem :=
  fun _ _ => rfl

theorem callerStackPreserved_trans {fp : BitVec 64} {aw : Nat}
    {m1 m2 m3 : BitVec 64 → BitVec 8}
    (h12 : CallerStackPreserved fp aw m1 m2) (h23 : CallerStackPreserved fp aw m2 m3) :
    CallerStackPreserved fp aw m1 m3 :=
  fun a ha => (h23 a ha).trans (h12 a ha)

/-- All slots in `env` that are currently shadowed (`env.lookup s.name ≠ some s`) retain
their memory bytes unchanged between `mem1` and `mem2`. -/
def ShadowedMemPreserved (env : LocalEnv) (fp : BitVec 64)
    (mem1 mem2 : BitVec 64 → BitVec 8) : Prop :=
  ∀ s ∈ env, env.lookup s.name ≠ some s →
    ∀ j : Nat, j < shapeWords s.shape →
      ∀ b : Nat, b < 8 →
        mem2 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
        mem1 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b)

theorem shadowedMemPreserved_refl (env : LocalEnv) (fp : BitVec 64) (mem : BitVec 64 → BitVec 8) :
    ShadowedMemPreserved env fp mem mem :=
  fun _ _ _ _ _ _ _ => rfl

theorem shadowedMemPreserved_trans {env : LocalEnv} {fp : BitVec 64}
    {m1 m2 m3 : BitVec 64 → BitVec 8}
    (h12 : ShadowedMemPreserved env fp m1 m2) (h23 : ShadowedMemPreserved env fp m2 m3) :
    ShadowedMemPreserved env fp m1 m3 :=
  fun s hs hsh j hj b hb => (h23 s hs hsh j hj b hb).trans (h12 s hs hsh j hj b hb)

/-! ## Slot address arithmetic and disjointness helpers -/

theorem slotsDisjoint_symm {s1 s2 : LocalSlot} (h : SlotsDisjoint s1 s2) : SlotsDisjoint s2 s1 :=
  fun j2 j1 hj2 hj1 heq => h j1 j2 hj1 hj2 heq.symm

theorem pairwise_slotsDisjoint_of_ne {env : LocalEnv}
    (hpw : env.Pairwise SlotsDisjoint) {s1 s2 : LocalSlot}
    (h1 : s1 ∈ env) (h2 : s2 ∈ env) (hne : s1 ≠ s2) : SlotsDisjoint s1 s2 := by
  induction env with
  | nil => cases h1
  | cons a rest ih =>
    simp only [List.pairwise_cons] at hpw
    simp only [List.mem_cons] at h1 h2
    rcases h1 with rfl | h1'
    · rcases h2 with rfl | h2'
      · exact absurd rfl hne
      · exact hpw.1 s2 h2'
    · rcases h2 with rfl | h2'
      · exact slotsDisjoint_symm (hpw.1 s1 h1')
      · exact ih hpw.2 h1' h2'

/-- Helper: `LocalEnv.lookup` finds a slot whose `.name` matches the queried name. -/
theorem localEnv_lookup_name {env : LocalEnv} {x : MlS} {s : LocalSlot}
    (h : env.lookup x = some s) : s.name = x := by
  have hp := List.find?_some h
  exact beq_iff_eq.mp hp

/-- Concrete `toNat`, alignment, domain, and region bounds for word `j` of a slot `s`
satisfying `SlotInRange fp fw aw s`. -/
theorem slotWord_addr_props {sub : Submission} (hadm : sub.Admitted)
    {fp : BitVec 64} {fw aw : Nat} {s : LocalSlot}
    (hfpA : fp.toNat % 8 = 0)
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hs : SlotInRange fp fw aw s) (j : Nat) (hj : j < shapeWords s.shape) :
    let off := s.fpOffset - 8 * (j : Int)
    let addr := fp + BitVec.ofInt 64 off
    asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true ∧
    addr.toNat % 8 = 0 ∧
    (addr.toNat : Int) = (fp.toNat : Int) + off ∧
    ((fp.toNat - 8 * fw ≤ addr.toNat ∧ addr.toNat + 8 ≤ fp.toNat) ∨
     (fp.toNat + 16 ≤ addr.toNat ∧ addr.toNat + 8 ≤ fp.toNat + 16 + 8 * aw)) ∧
    stackStart ≤ addr.toNat ∧ addr.toNat + 8 ≤ ramEnd ∧
    (∀ b : Nat, b < 8 → sub.programDomain (addr + BitVec.ofNat 64 b)) := by
  rcases hs.2 j hj with ⟨hoffOk, hreg, hmod8⟩
  set off := s.fpOffset - 8 * (j : Int)
  have hloS : 8 * fw ≤ fp.toNat := by
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have htoNat : ((fp + BitVec.ofInt 64 off).toNat : Int) = (fp.toNat : Int) + off := by
    rcases hreg with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · have hpos : off = -((-off).toNat : Int) := by omega
      have hbv : BitVec.ofInt 64 off = -BitVec.ofNat 64 (-off).toNat := by
        conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
      rw [hbv, ← BitVec.sub_eq_add_neg, BitVec.toNat_sub_of_le]
      · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]; omega
      · simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]
        omega
    · have hpos : off = (off.toNat : Int) := by omega
      have hbv : BitVec.ofInt 64 off = BitVec.ofNat 64 off.toNat := by
        conv_lhs => rw [hpos, BitVec.ofInt_natCast]
      rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : off.toNat < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + off.toNat < 2 ^ 64)]
      omega
  have hregNat : (fp.toNat - 8 * fw ≤ (fp + BitVec.ofInt 64 off).toNat ∧
      (fp + BitVec.ofInt 64 off).toNat + 8 ≤ fp.toNat) ∨
      (fp.toNat + 16 ≤ (fp + BitVec.ofInt 64 off).toNat ∧
      (fp + BitVec.ofInt 64 off).toNat + 8 ≤ fp.toNat + 16 + 8 * aw) := by
    rcases hreg with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · left; omega
    · right; omega
  have hstack : stackStart ≤ (fp + BitVec.ofInt 64 off).toNat := by
    rcases hregNat with ⟨h1, _⟩ | ⟨h1, _⟩ <;> omega
  have hram : (fp + BitVec.ofInt 64 off).toNat + 8 ≤ ramEnd := by
    rcases hregNat with ⟨_, h2⟩ | ⟨_, h2⟩ <;> omega
  refine ⟨hoffOk, by omega, htoNat, hregNat, hstack, hram, ?_⟩
  intro b hb
  apply stackByte_in_programDomain sub hadm
  unfold inStackBytes
  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
    Nat.mod_eq_of_lt (by omega : (fp + BitVec.ofInt 64 off).toNat + b < 2 ^ 64)]
  omega

/-- Byte-level disjointness of two words in disjoint (or distinct-index) slots. -/
theorem slot_byte_ne_of_off_ne {fp : BitVec 64} {fw aw : Nat} {s1 s2 : LocalSlot}
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hs1 : SlotInRange fp fw aw s1) (hs2 : SlotInRange fp fw aw s2)
    {j1 j2 : Nat} (hj1 : j1 < shapeWords s1.shape) (hj2 : j2 < shapeWords s2.shape)
    (hne : s1.fpOffset - 8 * (j1 : Int) ≠ s2.fpOffset - 8 * (j2 : Int))
    {b1 b2 : Nat} (hb1 : b1 < 8) (hb2 : b2 < 8) :
    fp + BitVec.ofInt 64 (s1.fpOffset - 8 * (j1 : Int)) + BitVec.ofNat 64 b1 ≠
    fp + BitVec.ofInt 64 (s2.fpOffset - 8 * (j2 : Int)) + BitVec.ofNat 64 b2 := by
  intro heq
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have hloS : 8 * fw ≤ fp.toNat := by
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
  have hto : ∀ (s : LocalSlot) (j : Nat), SlotInRange fp fw aw s → j < shapeWords s.shape →
      ((fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int))).toNat : Int) =
        (fp.toNat : Int) + (s.fpOffset - 8 * (j : Int)) ∧
      (s.fpOffset - 8 * (j : Int)) % 8 = 0 ∧
      (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int))).toNat + 8 ≤ ramEnd := by
    intro s j hs hj
    rcases hs.2 j hj with ⟨_, hreg, hmod8⟩
    set off := s.fpOffset - 8 * (j : Int)
    have htoN : ((fp + BitVec.ofInt 64 off).toNat : Int) = (fp.toNat : Int) + off := by
      rcases hreg with ⟨h1, h2⟩ | ⟨h1, h2⟩
      · have hpos : off = -((-off).toNat : Int) := by omega
        have hbv : BitVec.ofInt 64 off = -BitVec.ofNat 64 (-off).toNat := by
          conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
        rw [hbv, ← BitVec.sub_eq_add_neg, BitVec.toNat_sub_of_le]
        · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]; omega
        · simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]
          omega
      · have hpos : off = (off.toNat : Int) := by omega
        have hbv : BitVec.ofInt 64 off = BitVec.ofNat 64 off.toNat := by
          conv_lhs => rw [hpos, BitVec.ofInt_natCast]
        rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : off.toNat < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega : fp.toNat + off.toNat < 2 ^ 64)]
        omega
    exact ⟨htoN, hmod8, by rcases hreg with ⟨_, _⟩ | ⟨_, _⟩ <;> omega⟩
  obtain ⟨ht1, hm1, hr1⟩ := hto s1 j1 hs1 hj1
  obtain ⟨ht2, hm2, hr2⟩ := hto s2 j2 hs2 hj2
  set a1 := fp + BitVec.ofInt 64 (s1.fpOffset - 8 * (j1 : Int))
  set a2 := fp + BitVec.ofInt 64 (s2.fpOffset - 8 * (j2 : Int))
  have ha1 : (a1 + BitVec.ofNat 64 b1).toNat = a1.toNat + b1 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b1 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : a1.toNat + b1 < 2 ^ 64)]
  have ha2 : (a2 + BitVec.ofNat 64 b2).toNat = a2.toNat + b2 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b2 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : a2.toNat + b2 < 2 ^ 64)]
  have hnat := congrArg BitVec.toNat heq
  rw [ha1, ha2] at hnat
  omega

/-- Convenience: `fp + BitVec.ofInt 64 (off - 8 * j) = (fp + BitVec.ofInt 64 off) - BitVec.ofNat 64 (8 * j)`. -/
theorem fp_add_ofInt_sub (fp : BitVec 64) (off : Int) (j : Nat) :
    fp + BitVec.ofInt 64 (off - 8 * (j : Int)) =
    fp + BitVec.ofInt 64 off - BitVec.ofNat 64 (8 * j) := by
  have h1 : BitVec.ofInt 64 (off - 8 * (j : Int)) = BitVec.ofInt 64 off - BitVec.ofNat 64 (8 * j) := by
    rw [Int.sub_eq_add_neg, BitVec.ofInt_add, BitVec.ofInt_neg,
      show (8 * (j : Int)) = ((8 * j : Nat) : Int) by push_cast; rfl,
      BitVec.ofInt_natCast, ← BitVec.sub_eq_add_neg]
  rw [h1, BitVec.sub_eq_add_neg, BitVec.sub_eq_add_neg, BitVec.add_assoc]

/-- `StackMemFrame` at `sp = fp - 8 * fw` preserves `savedFp`, `savedRa`,
`CallerStackPreserved`, and `ShadowedMemPreserved`! -/
theorem frame_preserved_of_stackMemFrame {env : LocalEnv} {fp : BitVec 64} {fw aw need : Nat}
    {m1 m2 : BitVec 64 → BitVec 8} {savedFp savedRa : BitVec 64}
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hslots : ∀ s ∈ env, SlotInRange fp fw aw s)
    (hframe : StackMemFrame m1 m2 (fp - BitVec.ofNat 64 (8 * fw)) need)
    (hwsFp : wordStoredAt m1 fp savedFp) (hwsRa : wordStoredAt m1 (fp + 8) savedRa) :
    wordStoredAt m2 fp savedFp ∧
    wordStoredAt m2 (fp + 8) savedRa ∧
    CallerStackPreserved fp aw m1 m2 ∧
    ShadowedMemPreserved env fp m1 m2 := by
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have hloS : 8 * fw ≤ fp.toNat := by
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
  have hsp_toNat : (fp - BitVec.ofNat 64 (8 * fw)).toNat = fp.toNat - 8 * fw := by
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 8 * fw < 2 ^ 64)]
  refine ⟨?_, ?_, ?_, ?_⟩
  · apply wordStoredAt_congr hwsFp
    intro b hb
    apply hframe; right
    rw [hsp_toNat, BitVec.toNat_add, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : fp.toNat + b < 2 ^ 64)]
    omega
  · apply wordStoredAt_congr hwsRa
    intro b hb
    apply hframe; right
    have hfp8 : (fp + 8).toNat = fp.toNat + 8 := by
      rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega)]
    rw [hsp_toNat, BitVec.toNat_add, hfp8, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : fp.toNat + 8 + b < 2 ^ 64)]
    omega
  · intro a ha
    apply hframe; right; rw [hsp_toNat]; omega
  · intro s hs _ j hj b hb
    rcases (hslots s hs).2 j hj with ⟨_, hreg, _⟩
    set off := s.fpOffset - 8 * (j : Int)
    have htoN : ((fp + BitVec.ofInt 64 off).toNat : Int) = (fp.toNat : Int) + off := by
      rcases hreg with ⟨h1, h2⟩ | ⟨h1, h2⟩
      · have hpos : off = -((-off).toNat : Int) := by omega
        have hbv : BitVec.ofInt 64 off = -BitVec.ofNat 64 (-off).toNat := by
          conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
        rw [hbv, ← BitVec.sub_eq_add_neg, BitVec.toNat_sub_of_le]
        · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]; omega
        · simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]
          omega
      · have hpos : off = (off.toNat : Int) := by omega
        have hbv : BitVec.ofInt 64 off = BitVec.ofNat 64 off.toNat := by
          conv_lhs => rw [hpos, BitVec.ofInt_natCast]
        rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : off.toNat < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega : fp.toNat + off.toNat < 2 ^ 64)]
        omega
    apply hframe; right
    have hrange : fp.toNat - 8 * fw ≤ (fp + BitVec.ofInt 64 off).toNat ∧
        (fp + BitVec.ofInt 64 off).toNat + 8 ≤ ramEnd := by
      rcases hreg with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
    rw [hsp_toNat, BitVec.toNat_add, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : (fp + BitVec.ofInt 64 off).toNat + b < 2 ^ 64)]
    omega

/-! ## Local environment updates: active slot write, fresh `dec` slot push, and `dec` restore -/

/-- Helper: byte bounds of a single slot word `fp + ofInt (slot.fpOffset - 8 * i) + b`. -/
theorem slot_byte_bounds {fp : BitVec 64} {fw aw : Nat} {slot : LocalSlot}
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hslotIn : SlotInRange fp fw aw slot) {i b : Nat}
    (hi : i < shapeWords slot.shape) (hb : b < 8) :
    let a := fp + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int)) + BitVec.ofNat 64 b
    stackStart ≤ a.toNat ∧
    ((fp.toNat - 8 * fw ≤ a.toNat ∧ a.toNat < fp.toNat) ∨
     (fp.toNat + 16 ≤ a.toNat ∧ a.toNat < fp.toNat + 16 + 8 * aw)) := by
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have hloS : 8 * fw ≤ fp.toNat := by
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
  rcases hslotIn.2 i hi with ⟨_, hreg, _⟩
  have hoffEq : slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) := by omega
  rw [hoffEq]
  set off := slot.fpOffset - 8 * (i : Int)
  have htoN : ((fp + BitVec.ofInt 64 off).toNat : Int) = (fp.toNat : Int) + off := by
    rcases hreg with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · have hpos : off = -((-off).toNat : Int) := by omega
      have hbv : BitVec.ofInt 64 off = -BitVec.ofNat 64 (-off).toNat := by
        conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
      rw [hbv, ← BitVec.sub_eq_add_neg, BitVec.toNat_sub_of_le]
      · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]; omega
      · simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : (-off).toNat < 2 ^ 64)]
        omega
    · have hpos : off = (off.toNat : Int) := by omega
      have hbv : BitVec.ofInt 64 off = BitVec.ofNat 64 off.toNat := by
        conv_lhs => rw [hpos, BitVec.ofInt_natCast]
      rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : off.toNat < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + off.toNat < 2 ^ 64)]
      omega
  have hloB : (fp + BitVec.ofInt 64 off).toNat + b < 2 ^ 64 := by
    rcases hreg with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have haToNat : (fp + BitVec.ofInt 64 off + BitVec.ofNat 64 b).toNat =
      (fp + BitVec.ofInt 64 off).toNat + b := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt hloB]
  dsimp only
  rw [haToNat]
  rcases hreg with ⟨_, _⟩ | ⟨_, _⟩
  · exact ⟨by omega, Or.inl ⟨by omega, by omega⟩⟩
  · exact ⟨by omega, Or.inr ⟨by omega, by omega⟩⟩

/-- Updating memory solely within the words of an active slot `env.lookup x = some slot`
updates `LocalEnvRel` for `setVarHOLFinite x v panSt` while preserving `ProgramCodeLoaded`,
`OrdinaryMemRel`, `GlobalsRel`, `savedFp`/`savedRa`, `CallerStackPreserved`, and
`ShadowedMemPreserved`. -/
theorem mem_write_active_slot_preserves {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)}
    {K : NatE} (hadm : (mkSubmission decls K).Admitted)
    {env : LocalEnv} {fw aw : Nat} {fp savedFp savedRa : BitVec 64}
    {panSt : PanSemStateFiniteExact 64 σ} {mem1 mem2 : BitVec 64 → BitVec 8}
    {dom : BitVec 64 → Prop} {x : MlS} {slot : LocalSlot} {v : ValueHOL 64}
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hcode : ProgramCodeLoaded decls mem1 dom)
    (hord : OrdinaryMemRel panSt.memory mem1)
    (hglobs : GlobalsRel L panSt.globals mem1)
    (hloc : LocalEnvRel env fp fw aw panSt.locals mem1)
    (hwsFp : wordStoredAt mem1 fp savedFp) (hwsRa : wordStoredAt mem1 (fp + 8) savedRa)
    (hlu : env.lookup x = some slot)
    (hshv : shapeOfHOLExact v = slot.shape)
    (hwritten : ∀ (i : Nat) (hi : i < (flattenWords v).length),
      wordStoredAt mem2 (fp + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int))) (flattenWords v)[i])
    (hother : ∀ a : BitVec 64,
      (∀ i : Nat, i < shapeWords slot.shape → ∀ b : Nat, b < 8 →
        a ≠ fp + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int)) + BitVec.ofNat 64 b) →
      mem2 a = mem1 a) :
    ProgramCodeLoaded decls mem2 dom ∧
    OrdinaryMemRel panSt.memory mem2 ∧
    GlobalsRel L panSt.globals mem2 ∧
    LocalEnvRel env fp fw aw (setVarHOLFinite x v panSt).locals mem2 ∧
    wordStoredAt mem2 fp savedFp ∧
    wordStoredAt mem2 (fp + 8) savedRa ∧
    CallerStackPreserved fp aw mem1 mem2 ∧
    ShadowedMemPreserved env fp mem1 mem2 := by
  have hslotMem : slot ∈ env := List.mem_of_find?_eq_some hlu
  have hslotIn : SlotInRange fp fw aw slot := hloc.1 slot hslotMem
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have hpresBelowStack : ∀ a : BitVec 64, a.toNat < stackStart → mem2 a = mem1 a := by
    intro a ha
    apply hother a
    intro i hi b hb heq
    have := (slot_byte_bounds hfpB hslotIn hi hb).1
    rw [← heq] at this; omega
  have hcode2 : ProgramCodeLoaded decls mem2 dom := by
    apply programCodeLoaded_preserved_by_ram_write hadm hcode
    intro a ha; apply hpresBelowStack
    have hd := regions_disjoint; simp only [heapStart] at hd; omega
  have hord2 : OrdinaryMemRel panSt.memory mem2 := by
    intro a ha
    have h1 := hord a ha
    cases hm : panSt.memory a with
    | word w =>
      rw [hm] at h1
      apply wordStoredAt_congr h1
      intro b hb
      apply hpresBelowStack
      have hdom := (ordinaryDomain_iff a).mp ha
      unfold inOrdinaryBytes at hdom
      have hd := regions_disjoint
      have hhe8 : heapEnd % 8 = 0 := by decide
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
  have hglobs2 : GlobalsRel L panSt.globals mem2 := by
    refine ⟨hglobs.1, hglobs.2.1, fun i g hget => ?_⟩
    obtain ⟨w, hluG, hwsG⟩ := hglobs.2.2 i g hget
    refine ⟨w, hluG, wordStoredAt_congr hwsG fun b hb => ?_⟩
    apply hpresBelowStack
    have hilt : i < L.globals.length := (List.getElem?_eq_some_iff.mp hget).1
    have hgw := hglobs.1
    have hlt1 : heapEnd + 8 * i < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgw ⊢; omega
    have hlt2 : heapEnd + 8 * i + b < stackStart := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgw ⊢; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega)]
    exact hlt2
  have hwsFp2 : wordStoredAt mem2 fp savedFp := by
    apply wordStoredAt_congr hwsFp
    intro b hb
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hslotIn hi hbi).2
    rw [← heq] at hbd
    have hfpB' : (fp + BitVec.ofNat 64 b).toNat = fp.toNat + b := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + b < 2 ^ 64)]
    rw [hfpB'] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have hwsRa2 : wordStoredAt mem2 (fp + 8) savedRa := by
    apply wordStoredAt_congr hwsRa
    intro b hb
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hslotIn hi hbi).2
    rw [← heq] at hbd
    have hfp8 : (fp + 8).toNat = fp.toNat + 8 := by
      rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega)]
    have hfpB' : (fp + 8 + BitVec.ofNat 64 b).toNat = fp.toNat + 8 + b := by
      rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + 8 + b < 2 ^ 64)]
    rw [hfpB'] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have hcaller2 : CallerStackPreserved fp aw mem1 mem2 := by
    intro a ha
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hslotIn hi hbi).2
    rw [← heq] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have hshad2 : ShadowedMemPreserved env fp mem1 mem2 := by
    intro s hs hshad j hj b hb
    apply hother
    intro i hi bi hbi
    have hneSlot : s ≠ slot := by
      intro heq; subst heq
      have hname := localEnv_lookup_name hlu
      rw [hname] at hshad; exact hshad hlu
    have hdisj := pairwise_slotsDisjoint_of_ne hloc.2.1 hs hslotMem hneSlot
    have hoffEq : slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) := by omega
    rw [hoffEq]
    exact slot_byte_ne_of_off_ne hfpB (hloc.1 s hs) hslotIn hj hi (hdisj j i hj hi) hb hbi
  have hloc2 : LocalEnvRel env fp fw aw (setVarHOLFinite x v panSt).locals mem2 := by
    refine ⟨hloc.1, hloc.2.1, fun y s hluY => ?_⟩
    have hupd : (setVarHOLFinite x v panSt).locals.lookup y =
        if y = x then some v else panSt.locals.lookup y := by
      change (panSt.locals.update (x, v)).lookup y = _
      rw [HolFiniteMapExact.lookup_update_pointwise]
    rw [hupd]
    by_cases hyx : y = x
    · subst hyx
      rw [hlu] at hluY; simp only [Option.some.injEq] at hluY; subst hluY
      refine ⟨v, by simp, hshv, ?_⟩
      intro i hi
      have h1 := hwritten i hi
      have hoffEq : slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) := by omega
      rw [hoffEq, fp_add_ofInt_sub] at h1
      exact h1
    · rw [if_neg hyx]
      obtain ⟨vy, hvy, hshvy, hwsy⟩ := hloc.2.2 y s hluY
      refine ⟨vy, hvy, hshvy, ?_⟩
      have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
      have hneSlot : s ≠ slot := by
        intro heq; subst heq
        have h1 := localEnv_lookup_name hluY
        have h2 := localEnv_lookup_name hlu
        exact hyx (h1.symm.trans h2)
      have hdisj := pairwise_slotsDisjoint_of_ne hloc.2.1 hsMem hslotMem hneSlot
      have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
        rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hloc.1 s hsMem).1), hshvy]
      apply wordsStoredDown_congr hwsy
      intro i hi b hb
      apply hother
      intro k hk bk hbk
      rw [← fp_add_ofInt_sub, show slot.fpOffset + (-8) * (k : Int) = slot.fpOffset - 8 * (k : Int) by omega]
      exact slot_byte_ne_of_off_ne hfpB (hloc.1 s hsMem) hslotIn (by omega) hk
        (hdisj i k (by omega) hk) hb hbk
  exact ⟨hcode2, hord2, hglobs2, hloc2, hwsFp2, hwsRa2, hcaller2, hshad2⟩

/-- Allocating a fresh `dec`/`decCall` slot `s_new` at `-8 * (nextSlot + 1)` below `env`
(with `EnvSlotsAbove nextSlot env` and `nextSlot + shapeWords sh ≤ fw`) establishes
`LocalEnvRel (s_new :: env)` for `setVarHOLFinite x v panSt` and `EnvSlotsAbove (nextSlot + w) (s_new :: env)`
while preserving all other invariants and `env`'s slots (so `s_new :: env`'s shadowed slots stay intact!). -/
theorem mem_write_new_slot_preserves {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)}
    {K : NatE} (hadm : (mkSubmission decls K).Admitted)
    {env : LocalEnv} {nextSlot fw aw : Nat} {fp savedFp savedRa : BitVec 64}
    {panSt : PanSemStateFiniteExact 64 σ} {mem1 mem2 : BitVec 64 → BitVec 8}
    {dom : BitVec 64 → Prop} {x : MlS} {sh : ShapeHOL} {v : ValueHOL 64}
    (hfw256 : fw ≤ 256)
    (hfpB : stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd)
    (hcode : ProgramCodeLoaded decls mem1 dom)
    (hord : OrdinaryMemRel panSt.memory mem1)
    (hglobs : GlobalsRel L panSt.globals mem1)
    (hloc : LocalEnvRel env fp fw aw panSt.locals mem1)
    (habove : EnvSlotsAbove nextSlot env)
    (hwsFp : wordStoredAt mem1 fp savedFp) (hwsRa : wordStoredAt mem1 (fp + 8) savedRa)
    (hflat : isFlatShape sh = true)
    (hfit : nextSlot + shapeWords sh ≤ fw)
    (hshv : shapeOfHOLExact v = sh)
    (hwritten : ∀ (i : Nat) (hi : i < (flattenWords v).length),
      wordStoredAt mem2 (fp + BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int) + (-8) * (i : Int)))
        (flattenWords v)[i])
    (hother : ∀ a : BitVec 64,
      (∀ i : Nat, i < shapeWords sh → ∀ b : Nat, b < 8 →
        a ≠ fp + BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int) + (-8) * (i : Int)) + BitVec.ofNat 64 b) →
      mem2 a = mem1 a) :
    let sNew : LocalSlot := { name := x, shape := sh, fpOffset := -8 * ((nextSlot + 1 : Nat) : Int) }
    ProgramCodeLoaded decls mem2 dom ∧
    OrdinaryMemRel panSt.memory mem2 ∧
    GlobalsRel L panSt.globals mem2 ∧
    LocalEnvRel (sNew :: env) fp fw aw (setVarHOLFinite x v panSt).locals mem2 ∧
    EnvSlotsAbove (nextSlot + shapeWords sh) (sNew :: env) ∧
    wordStoredAt mem2 fp savedFp ∧
    wordStoredAt mem2 (fp + 8) savedRa ∧
    CallerStackPreserved fp aw mem1 mem2 ∧
    (∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
      mem2 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
      mem1 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b)) := by
  intro sNew
  have hsNewIn : SlotInRange fp fw aw sNew := by
    refine ⟨hflat, fun j hj => ?_⟩
    dsimp only [sNew] at hj ⊢
    set off := -8 * ((nextSlot + 1 : Nat) : Int) - 8 * (j : Int)
    have hoffOk : asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true := by
      simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
      have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
      have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
      have hto : (BitVec.ofInt 64 off).toInt = off := by
        rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
      exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩
    exact ⟨hoffOk, Or.inl ⟨by omega, by omega⟩, by omega⟩
  have hdisjNew : ∀ s ∈ env, SlotsDisjoint sNew s := by
    intro s hs j1 j2 hj1 hj2
    have hge := habove s hs j2 hj2
    dsimp only [sNew] at hj1 ⊢; omega
  have hpresEnv : ∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
      mem2 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
      mem1 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) := by
    intro s hs j hj b hb
    apply hother
    intro k hk bk hbk
    rw [show -8 * ((nextSlot + 1 : Nat) : Int) + (-8) * (k : Int) = sNew.fpOffset - 8 * (k : Int) by dsimp [sNew]; omega]
    exact slot_byte_ne_of_off_ne hfpB (hloc.1 s hs) hsNewIn hj hk (slotsDisjoint_symm (hdisjNew s hs) j k hj hk) hb hbk
  have hramLt : ramEnd < 2 ^ 64 := by decide
  have hpresBelowStack : ∀ a : BitVec 64, a.toNat < stackStart → mem2 a = mem1 a := by
    intro a ha
    apply hother a
    intro i hi b hb heq
    have := (slot_byte_bounds hfpB hsNewIn hi hb).1
    dsimp only [sNew] at this
    rw [← heq] at this; omega
  have hcode2 : ProgramCodeLoaded decls mem2 dom := by
    apply programCodeLoaded_preserved_by_ram_write hadm hcode
    intro a ha; apply hpresBelowStack
    have hd := regions_disjoint; simp only [heapStart] at hd; omega
  have hord2 : OrdinaryMemRel panSt.memory mem2 := by
    intro a ha
    have h1 := hord a ha
    cases hm : panSt.memory a with
    | word w =>
      rw [hm] at h1
      apply wordStoredAt_congr h1
      intro b hb
      apply hpresBelowStack
      have hdom := (ordinaryDomain_iff a).mp ha
      unfold inOrdinaryBytes at hdom
      have hd := regions_disjoint
      have hhe8 : heapEnd % 8 = 0 := by decide
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
  have hglobs2 : GlobalsRel L panSt.globals mem2 := by
    refine ⟨hglobs.1, hglobs.2.1, fun i g hget => ?_⟩
    obtain ⟨w, hluG, hwsG⟩ := hglobs.2.2 i g hget
    refine ⟨w, hluG, wordStoredAt_congr hwsG fun b hb => ?_⟩
    apply hpresBelowStack
    have hilt : i < L.globals.length := (List.getElem?_eq_some_iff.mp hget).1
    have hgw := hglobs.1
    have hlt1 : heapEnd + 8 * i < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgw ⊢; omega
    have hlt2 : heapEnd + 8 * i + b < stackStart := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgw ⊢; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega)]
    exact hlt2
  have hwsFp2 : wordStoredAt mem2 fp savedFp := by
    apply wordStoredAt_congr hwsFp
    intro b hb
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hsNewIn hi hbi).2
    dsimp only [sNew] at hbd
    rw [← heq] at hbd
    have hfpB' : (fp + BitVec.ofNat 64 b).toNat = fp.toNat + b := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + b < 2 ^ 64)]
    rw [hfpB'] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have hwsRa2 : wordStoredAt mem2 (fp + 8) savedRa := by
    apply wordStoredAt_congr hwsRa
    intro b hb
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hsNewIn hi hbi).2
    dsimp only [sNew] at hbd
    rw [← heq] at hbd
    have hfp8 : (fp + 8).toNat = fp.toNat + 8 := by
      rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega)]
    have hfpB' : (fp + 8 + BitVec.ofNat 64 b).toNat = fp.toNat + 8 + b := by
      rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : fp.toNat + 8 + b < 2 ^ 64)]
    rw [hfpB'] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have hcaller2 : CallerStackPreserved fp aw mem1 mem2 := by
    intro a ha
    apply hother
    intro i hi bi hbi heq
    have hbd := (slot_byte_bounds hfpB hsNewIn hi hbi).2
    dsimp only [sNew] at hbd
    rw [← heq] at hbd; rcases hbd with ⟨_, _⟩ | ⟨_, _⟩ <;> omega
  have habove2 : EnvSlotsAbove (nextSlot + shapeWords sh) (sNew :: env) := by
    intro s hs j hj
    simp only [List.mem_cons] at hs
    rcases hs with rfl | hs'
    · dsimp only [sNew] at hj ⊢; omega
    · have := habove s hs' j hj; omega
  have hloc2 : LocalEnvRel (sNew :: env) fp fw aw (setVarHOLFinite x v panSt).locals mem2 := by
    refine ⟨?_, List.pairwise_cons.mpr ⟨hdisjNew, hloc.2.1⟩, ?_⟩
    · intro s hs; simp only [List.mem_cons] at hs
      rcases hs with rfl | hs'; exact hsNewIn; exact hloc.1 s hs'
    · intro y s hluY
      have hupd : (setVarHOLFinite x v panSt).locals.lookup y =
          if y = x then some v else panSt.locals.lookup y := by
        change (panSt.locals.update (x, v)).lookup y = _
        rw [HolFiniteMapExact.lookup_update_pointwise]
      rw [hupd]
      simp only [LocalEnv.lookup, List.find?_cons] at hluY
      by_cases hyx : y = x
      · subst hyx
        have hbeq : (sNew.name == y) = true := by simp [sNew]
        simp only [hbeq, Option.some.injEq] at hluY; subst hluY
        refine ⟨v, by simp, hshv, ?_⟩
        intro i hi
        have h1 := hwritten i hi
        have hoffEq : -8 * ((nextSlot + 1 : Nat) : Int) + (-8) * (i : Int) = sNew.fpOffset - 8 * (i : Int) := by
          dsimp [sNew]; omega
        rw [hoffEq, fp_add_ofInt_sub] at h1
        exact h1
      · have hbeq : (sNew.name == y) = false := beq_eq_false_iff_ne.mpr (Ne.symm hyx)
        simp only [hbeq] at hluY
        rw [if_neg hyx]
        obtain ⟨vy, hvy, hshvy, hwsy⟩ := hloc.2.2 y s hluY
        refine ⟨vy, hvy, hshvy, ?_⟩
        have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
        have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
          rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hloc.1 s hsMem).1), hshvy]
        apply wordsStoredDown_congr hwsy
        intro i hi b hb
        rw [← fp_add_ofInt_sub]
        exact hpresEnv s hsMem i (by omega) b hb
  exact ⟨hcode2, hord2, hglobs2, hloc2, habove2, hwsFp2, hwsRa2, hcaller2, hpresEnv⟩

/-- Restoring `env` from `sNew :: env` after `.dec` / `.decCall` body finishes with
`locals := HolFiniteMapExact.resVarEq bodyLocals (x, oldLocals.lookup x)`. -/
theorem localEnvRel_restore_after_dec {env : LocalEnv} {nextSlot fw aw : Nat}
    {fp : BitVec 64} {x : MlS} {sh : ShapeHOL}
    {oldLocals bodyLocals : HolFiniteMapExact MlS (ValueHOL 64)}
    {mem0 mem1 mem2 : BitVec 64 → BitVec 8}
    (habove : EnvSlotsAbove nextSlot env)
    (hloc0 : LocalEnvRel env fp fw aw oldLocals mem0)
    (hpres01 : ∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
      mem1 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
      mem0 (fp + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b))
    (hloc2 : LocalEnvRel ({ name := x, shape := sh, fpOffset := -8 * ((nextSlot + 1 : Nat) : Int) } :: env)
      fp fw aw bodyLocals mem2)
    (hshad12 : ShadowedMemPreserved ({ name := x, shape := sh, fpOffset := -8 * ((nextSlot + 1 : Nat) : Int) } :: env)
      fp mem1 mem2) :
    LocalEnvRel env fp fw aw (HolFiniteMapExact.resVarEq bodyLocals (x, oldLocals.lookup x)) mem2 ∧
    ShadowedMemPreserved env fp mem0 mem2 := by
  let sNew : LocalSlot := { name := x, shape := sh, fpOffset := -8 * ((nextSlot + 1 : Nat) : Int) }
  have hsNeOfPos : ∀ s ∈ env, 0 < shapeWords s.shape → s ≠ sNew := by
    intro s hs hw heq
    have := habove s hs 0 hw
    rw [heq] at this; dsimp only [sNew] at this; omega
  have hresLookup : ∀ y : MlS,
      (HolFiniteMapExact.resVarEq bodyLocals (x, oldLocals.lookup x)).lookup y =
      if y = x then oldLocals.lookup x else bodyLocals.lookup y := by
    intro y
    unfold HolFiniteMapExact.resVarEq
    cases hox : oldLocals.lookup x with
    | none =>
      by_cases hyx : y = x <;> simp [HolFiniteMapExact.eraseEq, FDOMSUB_HOL, hyx]
    | some v =>
      by_cases hyx : y = x <;> simp [HolFiniteMapExact.updateEq, FUPDATE_HOL, hyx]
  refine ⟨⟨hloc0.1, hloc0.2.1, fun y s hluY => ?_⟩, ?_⟩
  · rw [hresLookup]
    by_cases hyx : y = x
    · subst hyx
      rw [if_pos rfl]
      obtain ⟨v, hv, hshv, hws0⟩ := hloc0.2.2 y s hluY
      refine ⟨v, hv, hshv, ?_⟩
      have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
      have hlenV : (flattenWords v).length = shapeWords s.shape := by
        rw [flattenWords_length_eq_shapeWords v (by rw [hshv]; exact (hloc0.1 s hsMem).1), hshv]
      apply wordsStoredDown_congr hws0
      intro j hj b hb
      rw [← fp_add_ofInt_sub]
      have hne : s ≠ sNew := hsNeOfPos s hsMem (by omega)
      have hshadNew : LocalEnv.lookup (sNew :: env) s.name ≠ some s := by
        have hname := localEnv_lookup_name hluY
        simp only [LocalEnv.lookup, List.find?_cons, hname]
        have hbeq : (sNew.name == y) = true := by simp [sNew]
        simp only [hbeq, ne_eq, Option.some.injEq]
        exact Ne.symm hne
      have h12 := hshad12 s (List.mem_cons_of_mem _ hsMem) hshadNew j (by omega) b hb
      have h01 := hpres01 s hsMem j (by omega) b hb
      exact h12.trans h01
    · rw [if_neg hyx]
      have hluNew : LocalEnv.lookup (sNew :: env) y = some s := by
        simp only [LocalEnv.lookup, List.find?_cons]
        have hbeq : (sNew.name == y) = false := beq_eq_false_iff_ne.mpr (Ne.symm hyx)
        simp only [hbeq]; exact hluY
      exact hloc2.2.2 y s hluNew
  · intro s hs hshad j hj b hb
    have hshadNew : LocalEnv.lookup (sNew :: env) s.name ≠ some s := by
      simp only [LocalEnv.lookup, List.find?_cons]
      by_cases hsn : s.name = x
      · have hbeq : (sNew.name == s.name) = true := by simp [sNew, hsn]
        simp only [hbeq, ne_eq, Option.some.injEq]
        exact Ne.symm (hsNeOfPos s hs (by omega))
      · have hbeq : (sNew.name == s.name) = false := beq_eq_false_iff_ne.mpr (Ne.symm hsn)
        simp only [hbeq]; exact hshad
    exact (hshad12 s (List.mem_cons_of_mem _ hs) hshadNew j hj b hb).trans (hpres01 s hs j hj b hb)

/-! ## Expression-list evaluation (`compileExpList_correct`) -/

/-- Execute `compileExpList L env args` in `progStepsLen (compileExpList L env args)` steps,
pushing `flattenWordsList vals` downward onto the stack and preserving `ExpRegsPreserved`
and `StackMemFrame`. -/
theorem compileExpList_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw ed : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (pc : Nat) (args : List (ExpHOL 64)) (vals : List (ValueHOL 64))
    [DecidablePred panSt.memaddrs]
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (compileExpList L env args))
    (hrange : PcExecRange pc (progBytesLen (compileExpList L env args)))
    (hwf : expListWf L env args = true)
    (hroom : stackStart + 8 * (fw + ed + expListStackNeed env args) ≤ (st.regs R_FP).toNat)
    (heval : evalListHOLFinite panSt args = some vals) :
    ExpPost decls K st panSt.ffi pc (compileExpList L env args)
      (expListStackNeed env args) (flattenWordsList vals) := by
  induction args generalizing vals ed pc st with
  | nil =>
    simp only [evalListHOLFinite, evalListHOLExact, Option.some.injEq] at heval
    subst heval
    simp only [ExpPost, compileExpList, progStepsLen_nil, progBytesLen_nil, Nat.add_zero]
    refine ⟨st, AsmRun.refl _ _ _, hrel.okBase, hpc,
      by simp [flattenWordsList], expRegsPreserved_refl _, wordsStoredDown_nil _ _,
      stackMemFrame_refl _ _ _⟩
  | cons a rest ih =>
    simp only [expListWf, Bool.and_eq_true] at hwf
    simp only [expListStackNeed] at hroom ⊢
    simp only [evalListHOLFinite, evalListHOLExact] at heval
    cases ha : evalHOLExact panSt.toExact a with
    | none => simp [ha] at heval
    | some va =>
      cases hrest : evalListHOLExact panSt.toExact rest with
      | none => simp [ha, hrest] at heval
      | some vrest =>
        simp only [ha, hrest, Option.some.injEq] at heval
        subst heval
        have hspOk := stateRel_stackOk hrel hroom
        simp only [compileExpList, progBytesLen_append, codeAt_append] at hcode hrange ⊢
        obtain ⟨hcA, hcRest⟩ := hcode
        obtain ⟨sha, hinfA, hshVa, hflatA⟩ := evalHOLFinite_shape hrel a hwf.1 va ha
        have hlenVa : (flattenWords va).length = expOutWords env a := by
          rw [flattenWords_length_eq_shapeWords va (by rw [hshVa]; exact hflatA), hshVa]
          simp [expOutWords, hinfA]
        obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
          compileExp_correct L decls K hadm env fw aw ed panSt st pc a va hrel hpc hcA
            (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf.1 (by omega) ha
        have hfp1 : st1.regs R_FP = st.regs R_FP :=
          hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
        have hrel1 : StateRel L decls K env fw aw (ed + expOutWords env a) panSt st1 :=
          stateRel_of_stackMemFrame hadm hrel hok1 hregs1
            (by rw [hsp1, hlenVa, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
            hspOk (by omega) (stackMemFrame_weaken hframe1 (by omega))
        have hcRest1 : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env a))
            (compileExpList L env rest) := by
          have hr : PcExecRange (pc + progBytesLen (compileExp L env a))
              (progBytesLen (compileExpList L env rest)) :=
            pcExecRange_sub hrange (by omega) (by omega)
          have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env a) := by
            rcases hr with ⟨x, _⟩ | ⟨x, _⟩
            · exact x
            · simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
          have hhi_c : pc + progBytesLen (compileExp L env a) + progBytesLen (compileExpList L env rest) ≤
              initialPc + codeSizeLimit := by
            rcases hr with ⟨_, b⟩ | ⟨_, b⟩
            · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
            · exact b
          rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
          apply codeAt_preserved_by_ram_write hlo_c hhi_c hcRest
          intro x hx
          apply hframe1; left
          have hd := regions_disjoint; have := hspOk.2.1; simp only [heapStart] at hd; omega
        obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
          ih (ed + expOutWords env a) st1 (pc + progBytesLen (compileExp L env a)) vrest hrel1
            hpc1 hcRest1 (pcExecRange_sub hrange (by omega) (by omega)) hwf.2
            (by rw [hfp1]; omega) hrest
        have hsp_ge : 8 * max (expStackNeed env a) (expOutWords env a + expListStackNeed env rest) ≤
            (st.regs R_SP).toNat := by
          have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
        have hframe12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
            (max (expStackNeed env a) (expOutWords env a + expListStackNeed env rest)) :=
          stackMemFrame_comp (k := expOutWords env a)
            (N := max (expStackNeed env a) (expOutWords env a + expListStackNeed env rest))
            hsp_ge hframe1 (by rw [hsp1, hlenVa] at hframe2; exact hframe2)
            (by omega) (by omega)
        have hws1_at2 : wordsStoredDown st2.mem (st.regs R_SP - 8) (flattenWords va) := by
          apply wordsStoredDown_congr hws1
          intro i hi b hb
          have hsp1_eq : st1.regs R_SP = st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords va).length) := hsp1
          rw [hsp1_eq] at hframe2
          apply hframe2; right
          have hleLen : 8 * (flattenWords va).length ≤ (st.regs R_SP).toNat := by
            have := expOutWords_le_stackNeed L env a hwf.1; omega
          have hspSub : (st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords va).length)).toNat =
              (st.regs R_SP).toNat - 8 * (flattenWords va).length := by
            rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
              BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_SP).isLt; omega)]
          have h8i : 8 * (i + 1) ≤ (st.regs R_SP).toNat := by omega
          have haddr : st.regs R_SP - 8 - BitVec.ofNat 64 (8 * i) =
              st.regs R_SP - BitVec.ofNat 64 (8 * (i + 1)) := by
            rw [BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]
            congr 2; omega
          have hlt2 : (st.regs R_SP).toNat - 8 * (i + 1) + b < 2 ^ 64 := by
            have := (st.regs R_SP).isLt; omega
          rw [hspSub, haddr, BitVec.toNat_add, BitVec.toNat_sub_of_le
            (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
            BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt (by have := (st.regs R_SP).isLt; omega : 8 * (i + 1) < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt2]
          omega
        refine ⟨st2, by rw [progStepsLen_append]; exact AsmRun.trans hrun1 hrun2, hok2,
          by rw [progBytesLen_append]; simpa only [Nat.add_assoc] using hpc2, ?_,
          expRegsPreserved_trans hregs1 hregs2, ?_, hframe12⟩
        · simp only [flattenWordsList, List.length_append]
          rw [hsp2, hsp1, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega
        · simp only [flattenWordsList]
          apply wordsStoredDown_append hws1_at2
          have haddr : st.regs R_SP - 8 - BitVec.ofNat 64 (8 * (flattenWords va).length) =
              st1.regs R_SP - 8 := by
            rw [hsp1, BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm]
          rwa [haddr]

/-! ## Unified Statement Postcondition (`StmtPost`) -/

/-- Postcondition for executing compiled Pancake statement `p` starting at `(panSt, st)`
when `evaluateHOLFiniteState panSt p = (res, panSt')` with `steps` RISC-V steps. -/
def StmtPost {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (p : ProgHOL 64) (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (steps : Nat) (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ) : Prop :=
  match res with
  | none =>
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
        StateRel L decls K env fw aw 0 panSt' st' ∧
        st'.pc = BitVec.ofNat 64 (curPc + stmtBytes L env nextSlot p) ∧
        st'.regs R_FP = st.regs R_FP ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
        ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem
  | some .break =>
      ∃ bpc : Nat, breakPc = some bpc ∧
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
        StateRel L decls K env fw aw 0 panSt' st' ∧
        st'.pc = BitVec.ofNat 64 bpc ∧
        st'.regs R_FP = st.regs R_FP ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
        ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem
  | some (.returned v) =>
      isFlatShape (shapeOfHOLExact v) = true ∧
      (flattenWords v).length ≤ 8 ∧
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
        AsmOkBase (mkSubmission decls K) st' ∧
        ProgramCodeLoaded decls st'.mem st'.memDomain ∧
        st'.pc = BitVec.ofNat 64 epiPc ∧
        st'.regs R_FP = st.regs R_FP ∧
        st'.regs R_BASE = BitVec.ofNat 64 sourceBase ∧
        st'.regs R_GP = BitVec.ofNat 64 heapEnd ∧
        st'.regs R_EXN = 0 ∧
        (∀ (i : Nat) (hi : i < (flattenWords v).length),
          st'.regs (R_RET0 + i) = (flattenWords v)[i]) ∧
        OrdinaryMemRel panSt'.memory st'.mem ∧
        GlobalsRel L panSt'.globals st'.mem ∧
        DeclsLoaded L decls panSt' ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem
  | some (.exception eid v) =>
      ∃ (id : Nat) (w : BitVec 64),
        L.exnId eid = some id ∧ 0 < id ∧ id ≤ 2047 ∧ v = .val (.word w) ∧
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
        AsmOkBase (mkSubmission decls K) st' ∧
        ProgramCodeLoaded decls st'.mem st'.memDomain ∧
        st'.pc = BitVec.ofNat 64 epiPc ∧
        st'.regs R_FP = st.regs R_FP ∧
        st'.regs R_BASE = BitVec.ofNat 64 sourceBase ∧
        st'.regs R_GP = BitVec.ofNat 64 heapEnd ∧
        st'.regs R_EXN = BitVec.ofNat 64 id ∧
        st'.regs R_RET0 = w ∧
        OrdinaryMemRel panSt'.memory st'.mem ∧
        GlobalsRel L panSt'.globals st'.mem ∧
        DeclsLoaded L decls panSt' ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem
  | some (.finalFfi ev) =>
      AsmHalt (mkSubmission decls K) st panSt.ffi steps (.ffiOutcome ev) panSt'.ffi
  | some .continue | some .error | some .timeOut => False

theorem stmtPost_weaken {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {nextSlot fw aw curPc epiPc : Nat} {breakPc : Option Nat}
    {p : ProgHOL 64} {savedFp savedRa : BitVec 64}
    {panSt panSt' : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    {s1 s2 : Nat} {res : Option (PanSemResultExact 64)}
    (h : StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa panSt st s1 res panSt')
    (hle : s1 ≤ s2) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa panSt st s2 res panSt' := by
  cases res with
  | none =>
    obtain ⟨st', hrun, hrest⟩ := h
    exact ⟨st', hrun.weaken hle, hrest⟩
  | some r =>
    cases r with
    | «break» =>
      obtain ⟨bpc, hbpc, st', hrun, hrest⟩ := h
      exact ⟨bpc, hbpc, st', hrun.weaken hle, hrest⟩
    | returned v =>
      obtain ⟨hf, hl, st', hrun, hrest⟩ := h
      exact ⟨hf, hl, st', hrun.weaken hle, hrest⟩
    | exception eid v =>
      obtain ⟨id, w, h1, h2, h3, h4, st', hrun, hrest⟩ := h
      exact ⟨id, w, h1, h2, h3, h4, st', hrun.weaken hle, hrest⟩
    | finalFfi ev => exact h.weaken hle
    | «continue» | error | timeOut => exact h

end InitECandidate.Solver.PanDirect
