import InitE.SubmissionModel
import InitE.SourceSemantics
import Flapjack.Compiler.Encoders.AsmSem.MemOps
import Flapjack.Byte.WordOfBytes

/-!
# Memory Layout and Little-Endian Word Encoding Lemmas

Relates `AsmState 64`'s byte-addressed memory (`BitVec 64 → BitVec 8`) to:
- Pancake's word-addressed `ordinaryDomain` (`[sourceBase, heapEnd)`),
- the 67 scalar globals (`[heapEnd, stackStart)`),
- the 16 MiB call/local/expression stack (`[stackStart, ramEnd)`),
- and the read-only code window (`[initialPc, initialPc + codeSizeLimit)`).
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Compiler.Encoders.Asm Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Backend.LabToTarget
open Classical

set_option autoImplicit false

/-! ## Region predicates and disjointness -/

theorem ramStart_le_sourceBase : ramStart ≤ sourceBase := by decide
theorem sourceBase_le_heapEnd : sourceBase ≤ heapEnd := by decide
theorem heapEnd_le_stackStart : heapEnd ≤ stackStart := by decide
theorem stackStart_le_ramEnd : stackStart ≤ ramEnd := by decide
theorem codeEnd_le_sourceBase : initialPc + codeSizeLimit ≤ sourceBase := by decide
theorem inputEnd_le_sourceBase : inputEnd ≤ sourceBase := by decide
theorem outputEnd_le_sourceBase : outputEnd ≤ sourceBase := by decide

def inCodeRegion (a : BitVec 64) : Prop :=
  initialPc ≤ a.toNat ∧ a.toNat < initialPc + codeSizeLimit

def inOrdinaryBytes (a : BitVec 64) : Prop :=
  sourceBase ≤ a.toNat ∧ a.toNat < heapEnd

def inGlobalsBytes (a : BitVec 64) : Prop :=
  heapEnd ≤ a.toNat ∧ a.toNat < stackStart

def inStackBytes (a : BitVec 64) : Prop :=
  stackStart ≤ a.toNat ∧ a.toNat < ramEnd

theorem ramByte_in_submissionMemoryDomain (a : BitVec 64)
    (hlo : sourceBase ≤ a.toNat) (hhi : a.toNat < ramEnd) :
    submissionMemoryDomain a := by
  have h1 := ramStart_le_sourceBase
  have h2 := inputEnd_le_sourceBase
  have h3 := outputEnd_le_sourceBase
  refine ⟨Or.inr ⟨by omega, hhi⟩, ?_⟩
  unfold submissionSharedDomain
  omega

theorem ramByte_in_programDomain (sub : Submission) (hadm : sub.Admitted)
    (a : BitVec 64) (hlo : sourceBase ≤ a.toNat) (hhi : a.toNat < ramEnd) :
    sub.programDomain a := by
  refine ⟨ramByte_in_submissionMemoryDomain a hlo hhi, ?_⟩
  intro i hi heq
  have hslot := hadm.ordinary_slots_loaded ⟨i, hi⟩
  dsimp only at hslot
  have hlim := hadm.code_limit
  have hcode := codeEnd_le_sourceBase
  have hnat : a.toNat =
      (BitVec.ofNat 64 sub.anchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))).toNat :=
    congrArg BitVec.toNat heq
  omega

theorem ordinaryByte_in_programDomain (sub : Submission) (hadm : sub.Admitted)
    (a : BitVec 64) (h : inOrdinaryBytes a) : sub.programDomain a := by
  unfold inOrdinaryBytes at h
  have h1 := heapEnd_le_stackStart
  have h2 := stackStart_le_ramEnd
  exact ramByte_in_programDomain sub hadm a h.1 (by omega)

theorem globalByte_in_programDomain (sub : Submission) (hadm : sub.Admitted)
    (a : BitVec 64) (h : inGlobalsBytes a) : sub.programDomain a := by
  unfold inGlobalsBytes at h
  have h1 := sourceBase_le_heapEnd
  have h2 := stackStart_le_ramEnd
  exact ramByte_in_programDomain sub hadm a (by omega) (by omega)

theorem stackByte_in_programDomain (sub : Submission) (hadm : sub.Admitted)
    (a : BitVec 64) (h : inStackBytes a) : sub.programDomain a := by
  unfold inStackBytes at h
  have h1 := sourceBase_le_heapEnd
  have h2 := heapEnd_le_stackStart
  exact ramByte_in_programDomain sub hadm a (by omega) h.2

/-- Exact characterization of `ordinaryDomain` as 8-byte-aligned addresses in `[sourceBase, heapEnd)`. -/
theorem ordinaryDomain_iff (a : BitVec 64) :
    ordinaryDomain a ↔ a.toNat % 8 = 0 ∧ inOrdinaryBytes a := by
  unfold ordinaryDomain inOrdinaryBytes
  rw [Flapjack.Compiler.Backend.StackRemove.mem_addresses]
  have hbiw : Flapjack.Compiler.Backend.StackRemove.bytesInWord 64 = BitVec.ofNat 64 8 := rfl
  constructor
  · rintro ⟨i, hi, rfl⟩
    rw [hbiw]
    simp only [sourceBase, heapStart, heapEnd, stackStart, ramEnd, ramStart, ramSize,
      stackSize, globalsWords] at hi ⊢
    rw [BitVec.ofNat_mul_ofNat, BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat]
    have hlt : 2701131776 + i * 8 < 2 ^ 64 := by omega
    rw [Nat.mod_eq_of_lt hlt]
    omega
  · rintro ⟨halign, hlo, hhi⟩
    refine ⟨(a.toNat - sourceBase) / 8, ?_, ?_⟩
    · simp only [sourceBase, heapStart, heapEnd, stackStart, ramEnd, ramStart, ramSize,
        stackSize, globalsWords] at hlo hhi ⊢
      omega
    · apply BitVec.eq_of_toNat_eq
      rw [hbiw, BitVec.ofNat_mul_ofNat, BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat]
      simp only [sourceBase, heapStart, heapEnd, stackStart, ramEnd, ramStart, ramSize,
        stackSize, globalsWords] at hlo hhi ⊢
      omega

theorem panByteAlignHOL_64 (a : BitVec 64) :
    panByteAlignHOL a = BitVec.ofNat 64 ((a.toNat / 8) * 8) := by
  unfold panByteAlignHOL
  rfl

theorem panByteAlignHOL_64_toNat (a : BitVec 64) :
    (panByteAlignHOL a).toNat = (a.toNat / 8) * 8 := by
  rw [panByteAlignHOL_64, BitVec.toNat_ofNat]
  have ha := a.isLt
  have : (a.toNat / 8) * 8 < 2 ^ 64 := by omega
  exact Nat.mod_eq_of_lt this

theorem panByteAlignHOL_add_mod (a : BitVec 64) :
    panByteAlignHOL a + BitVec.ofNat 64 (a.toNat % 8) = a := by
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_add, panByteAlignHOL_64_toNat, BitVec.toNat_ofNat]
  have ha := a.isLt
  have h1 : a.toNat % 8 < 2 ^ 64 := by omega
  rw [Nat.mod_eq_of_lt h1]
  have h2 : (a.toNat / 8) * 8 + a.toNat % 8 = a.toNat := by omega
  rw [h2, Nat.mod_eq_of_lt ha]

theorem ordinaryDomain_byteAlign_iff (a : BitVec 64) :
    ordinaryDomain (panByteAlignHOL a) ↔ inOrdinaryBytes a := by
  rw [ordinaryDomain_iff]
  unfold inOrdinaryBytes
  rw [panByteAlignHOL_64_toNat]
  simp only [sourceBase, heapEnd, stackStart, ramEnd, ramStart, ramSize,
    stackSize, globalsWords]
  omega

/-! ## Little-endian 64-bit word encoding in byte memory -/

/-- Byte `i` (little-endian, `0 ≤ i < 8`) of a 64-bit word. -/
def byteOfWord (w : BitVec 64) (i : Nat) : BitVec 8 :=
  BitVec.ofNat 8 ((w.toNat / 256 ^ i) % 256)

theorem byteOfWord_eq_setWidth_ushift (w : BitVec 64) (i : Nat) :
    byteOfWord w i = (w >>> (8 * i)).setWidth 8 := by
  apply BitVec.eq_of_toNat_eq
  simp only [byteOfWord, BitVec.toNat_ofNat, BitVec.toNat_setWidth, BitVec.toNat_ushiftRight]
  have hpow : 2 ^ (8 * i) = 256 ^ i := by
    rw [Nat.pow_mul]
  rw [Nat.shiftRight_eq_div_pow, hpow, show (2 ^ 8 : Nat) = 256 from rfl, Nat.mod_mod]

theorem byteOfWord_zero (i : Nat) : byteOfWord 0 i = 0 := by
  simp [byteOfWord]

/-- Word `w` is stored little-endian in bytes `[a, a+8)`. -/
def wordStoredAt (mem : BitVec 64 → BitVec 8) (a : BitVec 64) (w : BitVec 64) : Prop :=
  ∀ i : Nat, i < 8 → mem (a + BitVec.ofNat 64 i) = byteOfWord w i

theorem wordStoredAt_congr {m1 m2 : BitVec 64 → BitVec 8} {a w : BitVec 64}
    (h : wordStoredAt m1 a w)
    (heq : ∀ i : Nat, i < 8 → m2 (a + BitVec.ofNat 64 i) = m1 (a + BitVec.ofNat 64 i)) :
    wordStoredAt m2 a w := by
  intro i hi
  rw [heq i hi, h i hi]

/-- Reassembling the 8 little-endian bytes of `w` recovers `w`. -/
theorem reassemble_bytes_64 (w : BitVec 64) :
    let b := byteOfWord w
    (((((((BitVec.setWidth 64 (b 7) <<< 8 ||| BitVec.setWidth 64 (b 6)) <<< 8 |||
      BitVec.setWidth 64 (b 5)) <<< 8 ||| BitVec.setWidth 64 (b 4)) <<< 8 |||
      BitVec.setWidth 64 (b 3)) <<< 8 ||| BitVec.setWidth 64 (b 2)) <<< 8 |||
      BitVec.setWidth 64 (b 1)) <<< 8 ||| BitVec.setWidth 64 (b 0)) = w := by
  intro b
  apply BitVec.eq_of_getLsbD_eq
  intro j hj
  simp only [b, byteOfWord_eq_setWidth_ushift, BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft,
    BitVec.getLsbD_setWidth, BitVec.getLsbD_ushiftRight]
  have hcase : j < 8 ∨ (8 ≤ j ∧ j < 16) ∨ (16 ≤ j ∧ j < 24) ∨
      (24 ≤ j ∧ j < 32) ∨ (32 ≤ j ∧ j < 40) ∨ (40 ≤ j ∧ j < 48) ∨
      (48 ≤ j ∧ j < 56) ∨ (56 ≤ j ∧ j < 64) := by omega
  rcases hcase with h | ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩
  · simp [show j < 8 by omega, hj]
  · simp [show ¬(j < 8) by omega, show j - 8 < 8 by omega, show 8 + (j - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show j - 8 - 8 < 8 by omega,
      show 16 + (j - 8 - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show ¬(j - 8 - 8 < 8) by omega,
      show j - 8 - 8 - 8 < 8 by omega, show 24 + (j - 8 - 8 - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show ¬(j - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 < 8) by omega, show j - 8 - 8 - 8 - 8 < 8 by omega,
      show 32 + (j - 8 - 8 - 8 - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show ¬(j - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 < 8) by omega, show ¬(j - 8 - 8 - 8 - 8 < 8) by omega,
      show j - 8 - 8 - 8 - 8 - 8 < 8 by omega, show 40 + (j - 8 - 8 - 8 - 8 - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show ¬(j - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 < 8) by omega, show ¬(j - 8 - 8 - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 - 8 - 8 < 8) by omega, show j - 8 - 8 - 8 - 8 - 8 - 8 < 8 by omega,
      show 48 + (j - 8 - 8 - 8 - 8 - 8 - 8) = j by omega, hj]
  · simp [show ¬(j < 8) by omega, show ¬(j - 8 < 8) by omega, show ¬(j - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 < 8) by omega, show ¬(j - 8 - 8 - 8 - 8 < 8) by omega,
      show ¬(j - 8 - 8 - 8 - 8 - 8 < 8) by omega, show ¬(j - 8 - 8 - 8 - 8 - 8 - 8 < 8) by omega,
      show j - 8 - 8 - 8 - 8 - 8 - 8 - 8 < 8 by omega,
      show 56 + (j - 8 - 8 - 8 - 8 - 8 - 8 - 8) = j by omega, hj]

/-- Auxiliary address-step identity. -/
theorem bv64_add_one_add (a : BitVec 64) (n : Nat) :
    (a + 1) + BitVec.ofNat 64 n = a + BitVec.ofNat 64 (n + 1) := by
  rw [BitVec.ofNat_add, show BitVec.ofNat 64 1 = 1 from rfl, BitVec.add_assoc,
    BitVec.add_comm (1 : BitVec 64)]

private theorem assertState_true_eq (s : AsmState 64) {p : Prop} (hp : p) :
    assertState (decide p) s = s := by
  cases s
  simp only [assertState, decide_eq_true_eq.mpr hp, Bool.not_true, Bool.false_or]

private theorem ushiftRight_ushiftRight_64 (w : BitVec 64) (m n : Nat) :
    (w >>> m) >>> n = w >>> (m + n) := by
  apply BitVec.eq_of_toNat_eq
  simp only [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, Nat.div_div_eq_div_mul,
    ← Nat.pow_add]

private theorem readMemWord_step_le (s : AsmState 64) (a : BitVec 64) (n : Nat)
    (hbe : s.be = false) (hdom : s.memDomain a) {acc : BitVec 64}
    (hrest : readMemWord (resultWidth := 64) (a + 1) n s = (acc, s)) :
    readMemWord (resultWidth := 64) a (n + 1) s =
      ((acc <<< (8 : Nat)) ||| BitVec.setWidth 64 (s.mem a), s) := by
  rw [readMemWord_succ, if_neg (by rw [hbe]; decide), hrest]
  dsimp only
  rw [assertState_true_eq _ hdom]
  rfl

/-- Reading an 8-byte little-endian word from `AsmState 64` with `be = false` and `failed = false`. -/
theorem readMemWord_8_le (s : AsmState 64) (a w : BitVec 64)
    (hbe : s.be = false) (_hfail : s.failed = false)
    (hdom : ∀ i : Nat, i < 8 → s.memDomain (a + BitVec.ofNat 64 i))
    (hword : wordStoredAt s.mem a w) :
    readMemWord (resultWidth := 64) a 8 s = (w, s) := by
  have hd : ∀ k : Nat, k < 8 → s.memDomain (a + BitVec.ofNat 64 k) := hdom
  have hm : ∀ k : Nat, k < 8 → s.mem (a + BitVec.ofNat 64 k) = byteOfWord w k := hword
  have ha0 : a + BitVec.ofNat 64 0 = a := by simp
  have hd0 : s.memDomain a := by have := hd 0 (by omega); rwa [ha0] at this
  have hm0 : s.mem a = byteOfWord w 0 := by have := hm 0 (by omega); rwa [ha0] at this
  have hstep_add : ∀ k : Nat, (a + BitVec.ofNat 64 k) + 1 = a + BitVec.ofNat 64 (k + 1) := by
    intro k; rw [BitVec.ofNat_add, show BitVec.ofNat 64 1 = 1 from rfl, BitVec.add_assoc]
  have r0 : readMemWord (resultWidth := 64) (a + BitVec.ofNat 64 8) 0 s = (0, s) := rfl
  have r1 : readMemWord (resultWidth := 64) (a + BitVec.ofNat 64 7) 1 s =
      (((0 : BitVec 64) <<< (8 : Nat)) ||| BitVec.setWidth 64 (byteOfWord w 7), s) := by
    rw [← hm 7 (by omega)]
    exact readMemWord_step_le s (a + BitVec.ofNat 64 7) 0 hbe (hd 7 (by omega)) (by rw [hstep_add]; exact r0)
  have hz : ((0 : BitVec 64) <<< (8 : Nat)) ||| BitVec.setWidth 64 (byteOfWord w 7) =
      BitVec.setWidth 64 (byteOfWord w 7) := by simp
  rw [hz] at r1
  have r2 := readMemWord_step_le s (a + BitVec.ofNat 64 6) 1 hbe (hd 6 (by omega)) (by rw [hstep_add]; exact r1)
  rw [hm 6 (by omega)] at r2
  have r3 := readMemWord_step_le s (a + BitVec.ofNat 64 5) 2 hbe (hd 5 (by omega)) (by rw [hstep_add]; exact r2)
  rw [hm 5 (by omega)] at r3
  have r4 := readMemWord_step_le s (a + BitVec.ofNat 64 4) 3 hbe (hd 4 (by omega)) (by rw [hstep_add]; exact r3)
  rw [hm 4 (by omega)] at r4
  have r5 := readMemWord_step_le s (a + BitVec.ofNat 64 3) 4 hbe (hd 3 (by omega)) (by rw [hstep_add]; exact r4)
  rw [hm 3 (by omega)] at r5
  have r6 := readMemWord_step_le s (a + BitVec.ofNat 64 2) 5 hbe (hd 2 (by omega)) (by rw [hstep_add]; exact r5)
  rw [hm 2 (by omega)] at r6
  have r7 := readMemWord_step_le s (a + BitVec.ofNat 64 1) 6 hbe (hd 1 (by omega)) (by rw [hstep_add]; exact r6)
  rw [hm 1 (by omega)] at r7
  have r8 := readMemWord_step_le s a 7 hbe hd0 (by exact r7)
  rw [hm0] at r8
  rw [r8]
  exact Prod.ext (reassemble_bytes_64 w) rfl

/-- Memory update writing word `w` little-endian at `[a, a+8)`. -/
def memWriteWord64 (mem : BitVec 64 → BitVec 8) (a w : BitVec 64) : BitVec 64 → BitVec 8 :=
  fun x =>
    if x = a then byteOfWord w 0
    else if x = a + 1 then byteOfWord w 1
    else if x = a + 2 then byteOfWord w 2
    else if x = a + 3 then byteOfWord w 3
    else if x = a + 4 then byteOfWord w 4
    else if x = a + 5 then byteOfWord w 5
    else if x = a + 6 then byteOfWord w 6
    else if x = a + 7 then byteOfWord w 7
    else mem x

private theorem bv64_add_ne (a : BitVec 64) (x y : BitVec 64) (hne : x ≠ y) :
    a + x ≠ a + y := fun h => hne (add_left_cancel h)

theorem wordStoredAt_memWriteWord64 (mem : BitVec 64 → BitVec 8) (a w : BitVec 64) :
    wordStoredAt (memWriteWord64 mem a w) a w := by
  intro i hi
  have h0 : a + BitVec.ofNat 64 0 = a := by simp
  have hne0 : ∀ x : BitVec 64, x ≠ 0 → a + x ≠ a := fun x hx h =>
    hx (add_left_cancel (h.trans (BitVec.add_zero a).symm))
  have hi_cases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 := by omega
  rcases hi_cases with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> unfold memWriteWord64
  · rw [h0, if_pos rfl]
  · rw [if_neg (hne0 _ (by decide)), if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)), if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_pos (by rfl)]
  · rw [if_neg (hne0 _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_neg (bv64_add_ne a _ _ (by decide)),
        if_neg (bv64_add_ne a _ _ (by decide)), if_pos (by rfl)]

theorem memWriteWord64_other (mem : BitVec 64 → BitVec 8) (a w x : BitVec 64)
    (h : ∀ i : Nat, i < 8 → x ≠ a + BitVec.ofNat 64 i) :
    memWriteWord64 mem a w x = mem x := by
  unfold memWriteWord64
  have h0 : x ≠ a := by simpa using h 0 (by omega)
  have h1 : x ≠ a + 1 := by simpa using h 1 (by omega)
  have h2 : x ≠ a + 2 := by simpa using h 2 (by omega)
  have h3 : x ≠ a + 3 := by simpa using h 3 (by omega)
  have h4 : x ≠ a + 4 := by simpa using h 4 (by omega)
  have h5 : x ≠ a + 5 := by simpa using h 5 (by omega)
  have h6 : x ≠ a + 6 := by simpa using h 6 (by omega)
  have h7 : x ≠ a + 7 := by simpa using h 7 (by omega)
  rw [if_neg h0, if_neg h1, if_neg h2, if_neg h3, if_neg h4, if_neg h5, if_neg h6, if_neg h7]

private theorem writeMemWord_step_le (s : AsmState 64) (a w : BitVec 64) (n : Nat)
    (hbe : s.be = false) (hdom : s.memDomain a) {m : BitVec 64 → BitVec 8}
    (hrest : writeMemWord (valueWidth := 64) (a + 1) n (w >>> (8 : Nat)) s = { s with mem := m }) :
    writeMemWord (valueWidth := 64) a (n + 1) w s =
      { s with mem := fun x => if x = a then BitVec.setWidth 8 w else m x } := by
  rw [writeMemWord_succ, if_neg (by rw [hbe]; decide), hrest]
  dsimp only
  rw [assertState_true_eq _ hdom]
  rfl

theorem writeMemWord_8_le (s : AsmState 64) (a w : BitVec 64)
    (hbe : s.be = false) (_hfail : s.failed = false)
    (hdom : ∀ i : Nat, i < 8 → s.memDomain (a + BitVec.ofNat 64 i)) :
    writeMemWord (valueWidth := 64) a 8 w s =
      { s with mem := memWriteWord64 s.mem a w } := by
  have ha0 : a + BitVec.ofNat 64 0 = a := by simp
  have hd0 : s.memDomain a := by have := hdom 0 (by omega); rwa [ha0] at this
  have hstep_add : ∀ k : Nat, (a + BitVec.ofNat 64 k) + 1 = a + BitVec.ofNat 64 (k + 1) := by
    intro k; rw [BitVec.ofNat_add, show BitVec.ofNat 64 1 = 1 from rfl, BitVec.add_assoc]
  have w0 : writeMemWord (valueWidth := 64) (a + BitVec.ofNat 64 8) 0 (w >>> (64 : Nat)) s =
      { s with mem := s.mem } := rfl
  have w1 := writeMemWord_step_le s (a + BitVec.ofNat 64 7) (w >>> (56 : Nat)) 0 hbe (hdom 7 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w0)
  have w2 := writeMemWord_step_le s (a + BitVec.ofNat 64 6) (w >>> (48 : Nat)) 1 hbe (hdom 6 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w1)
  have w3 := writeMemWord_step_le s (a + BitVec.ofNat 64 5) (w >>> (40 : Nat)) 2 hbe (hdom 5 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w2)
  have w4 := writeMemWord_step_le s (a + BitVec.ofNat 64 4) (w >>> (32 : Nat)) 3 hbe (hdom 4 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w3)
  have w5 := writeMemWord_step_le s (a + BitVec.ofNat 64 3) (w >>> (24 : Nat)) 4 hbe (hdom 3 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w4)
  have w6 := writeMemWord_step_le s (a + BitVec.ofNat 64 2) (w >>> (16 : Nat)) 5 hbe (hdom 2 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w5)
  have w7 := writeMemWord_step_le s (a + BitVec.ofNat 64 1) (w >>> (8 : Nat)) 6 hbe (hdom 1 (by omega))
    (by rw [hstep_add, ushiftRight_ushiftRight_64]; exact w6)
  have w8 := writeMemWord_step_le s a w 7 hbe hd0 (by exact w7)
  rw [w8]
  congr 1
  funext x
  unfold memWriteWord64
  simp only [byteOfWord_eq_setWidth_ushift, Nat.mul_zero, BitVec.ushiftRight_zero]
  rfl

/-- Reading 1 byte via `readMemWord a 1 s`. -/
theorem readMemWord_1_le (s : AsmState 64) (a : BitVec 64)
    (hfail : s.failed = false) (hdom : s.memDomain a) :
    readMemWord (resultWidth := 64) a 1 s = (BitVec.setWidth 64 (s.mem a), s) := by
  rw [readMemWord_succ]
  dsimp only [readMemWord, readMem]
  rw [assertState_true_eq _ hdom]
  simp

/-- Writing 1 byte via `writeMemWord a 1 w s`. -/
theorem writeMemWord_1_le (s : AsmState 64) (a w : BitVec 64)
    (hfail : s.failed = false) (hdom : s.memDomain a) :
    writeMemWord (valueWidth := 64) a 1 w s = updMem a (BitVec.setWidth 8 w) s := by
  rw [writeMemWord_succ]
  dsimp only [writeMemWord]
  rw [assertState_true_eq _ hdom]

/-! ## Bridge between `byteOfWord` and Pancake byte operations -/

theorem panGetByteWord8HOL_eq_byteOfWord (a w : BitVec 64) :
    panGetByteWord8HOL a w false = byteOfWord w (a.toNat % 8) := by
  rfl

theorem panGetByteHOL_toNat_eq_byteOfWord (a w : BitVec 64) :
    (panGetByteHOL a w false).toNat = (byteOfWord w (a.toNat % 8)).toNat := by
  simp only [panGetByteHOL, byteOfWord, Bool.false_eq_true, ↓reduceIte,
    UInt8.toNat_ofNat, BitVec.toNat_ofNat]
  rfl

/-- Updating byte `a` of memory holding word `w` at `panByteAlignHOL a` yields `panSetByteHOL`. -/
theorem wordStoredAt_updMem_byte (mem : BitVec 64 → BitVec 8)
    (a w v : BitVec 64)
    (hword : wordStoredAt mem (panByteAlignHOL a) w) :
    wordStoredAt (fun x => if x = a then BitVec.setWidth 8 v else mem x)
      (panByteAlignHOL a)
      (panSetByteHOL a (BitVec.ofNat 64 (UInt8.ofNat v.toNat).toNat) w false) := by
  intro i hi
  have hmod : a.toNat % 8 < 8 := Nat.mod_lt _ (by omega)
  have ha_eq : panByteAlignHOL a + BitVec.ofNat 64 (a.toNat % 8) = a :=
    panByteAlignHOL_add_mod a
  have hnew_byte : ∀ k, k < 8 →
      byteOfWord (panSetByteHOL a (BitVec.ofNat 64 (UInt8.ofNat v.toNat).toNat) w false) k =
      if k = a.toNat % 8 then BitVec.setWidth 8 v else byteOfWord w k := by
    intro k hk
    unfold panSetByteHOL byteOfWord
    simp only [Bool.false_eq_true, ↓reduceIte]
    have hidx : a.toNat % (64 / 8) = a.toNat % 8 := rfl
    rw [hidx]
    set j := a.toNat % 8
    have hj : j < 8 := hmod
    have hv8 : (BitVec.ofNat 64 (UInt8.ofNat v.toNat).toNat).toNat % 256 = v.toNat % 256 := by
      simp [UInt8.toNat_ofNat, BitVec.toNat_ofNat]
    rw [hv8]
    have hbound : w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j +
        w.toNat / (256 ^ j * 256) * (256 ^ j * 256) < 2 ^ 64 := by
      have hw := w.isLt
      have hpow_le : 256 ^ j * 256 ≤ 2 ^ 64 := by
        have : 256 ^ (j + 1) ≤ 256 ^ 8 := Nat.pow_le_pow_right (by omega) (by omega)
        have h8 : 256 ^ 8 = 2 ^ 64 := by decide
        have hmul : 256 ^ j * 256 = 256 ^ (j + 1) := by rw [Nat.pow_succ]
        omega
      have hdiv : w.toNat / (256 ^ j * 256) * (256 ^ j * 256) +
          (256 ^ j * 256) ≤ 2 ^ 64 := by
        have h1 : w.toNat / (256 ^ j * 256) < 2 ^ 64 / (256 ^ j * 256) := by
          have hdvd : (256 ^ j * 256) ∣ 2 ^ 64 := by
            have : j + 1 ≤ 8 := by omega
            refine ⟨256 ^ (8 - (j + 1)), ?_⟩
            have h8 : 256 ^ 8 = 2 ^ 64 := by decide
            rw [← h8, ← Nat.pow_succ, ← Nat.pow_add]
            congr 1; omega
          obtain ⟨q, hq⟩ := hdvd
          rw [hq, Nat.mul_div_cancel_left _ (by positivity)]
          exact Nat.div_lt_of_lt_mul (by omega)
        have hdvd : (256 ^ j * 256) ∣ 2 ^ 64 := by
          refine ⟨256 ^ (8 - (j + 1)), ?_⟩
          have h8 : 256 ^ 8 = 2 ^ 64 := by decide
          rw [← h8, ← Nat.pow_succ, ← Nat.pow_add]
          congr 1; omega
        obtain ⟨q, hq⟩ := hdvd
        rw [hq]
        have : w.toNat / (256 ^ j * 256) + 1 ≤ q := by
          have : w.toNat / (256 ^ j * 256) < q := Nat.div_lt_of_lt_mul (by rw [← hq]; exact hw)
          omega
        calc w.toNat / (256 ^ j * 256) * (256 ^ j * 256) + 256 ^ j * 256
            = (w.toNat / (256 ^ j * 256) + 1) * (256 ^ j * 256) := by ring
          _ ≤ q * (256 ^ j * 256) := Nat.mul_le_mul_right _ this
          _ = 256 ^ j * 256 * q := Nat.mul_comm _ _
      have hlow : w.toNat % 256 ^ j < 256 ^ j := Nat.mod_lt _ (by positivity)
      have hmid : v.toNat % 256 < 256 := Nat.mod_lt _ (by omega)
      have hsum : w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j < 256 ^ j * 256 := by
        calc w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j
            < 256 ^ j + v.toNat % 256 * 256 ^ j := by omega
          _ = (v.toNat % 256 + 1) * 256 ^ j := by ring
          _ ≤ 256 * 256 ^ j := Nat.mul_le_mul_right _ (by omega)
          _ = 256 ^ j * 256 := Nat.mul_comm _ _
      omega
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hbound]
    apply BitVec.eq_of_toNat_eq
    by_cases hkj : k = j
    · subst hkj
      simp only [↓reduceIte, BitVec.toNat_ofNat, BitVec.toNat_setWidth]
      have hpos : 0 < 256 ^ j := by positivity
      have hlow : w.toNat % 256 ^ j < 256 ^ j := Nat.mod_lt _ hpos
      have h1 : (w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j +
          w.toNat / (256 ^ j * 256) * (256 ^ j * 256)) / 256 ^ j =
          v.toNat % 256 + w.toNat / (256 ^ j * 256) * 256 := by
        have hrew : w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j +
            w.toNat / (256 ^ j * 256) * (256 ^ j * 256) =
            w.toNat % 256 ^ j + (v.toNat % 256 + w.toNat / (256 ^ j * 256) * 256) * 256 ^ j := by
          ring
        rw [hrew, Nat.add_mul_div_right _ _ hpos, Nat.div_eq_of_lt hlow, Nat.zero_add]
      rw [h1, Nat.add_mul_mod_self_right, Nat.mod_mod, show (2 ^ 8 : Nat) = 256 from rfl, Nat.mod_mod]
    · simp only [hkj, ↓reduceIte, BitVec.toNat_ofNat]
      have hcases : k < j ∨ j < k := by omega
      rcases hcases with hlt | hgt
      · -- k < j: 256^(k+1) divides 256^j
        have hpos : 0 < 256 ^ k := by positivity
        have hdvd : 256 ^ k * 256 ∣ 256 ^ j := by
          refine ⟨256 ^ (j - (k + 1)), ?_⟩
          rw [← Nat.pow_succ, ← Nat.pow_add]
          congr 1; omega
        obtain ⟨q, hq⟩ := hdvd
        have hrew : w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j +
            w.toNat / (256 ^ j * 256) * (256 ^ j * 256) =
            w.toNat % 256 ^ j + (v.toNat % 256 * q + w.toNat / (256 ^ j * 256) * q * 256) *
              (256 ^ k * 256) := by
          rw [hq]; ring
        rw [hrew]
        have hdiv1 : (w.toNat % 256 ^ j +
            (v.toNat % 256 * q + w.toNat / (256 ^ j * 256) * q * 256) * (256 ^ k * 256)) / 256 ^ k =
            (w.toNat % 256 ^ j) / 256 ^ k +
            (v.toNat % 256 * q + w.toNat / (256 ^ j * 256) * q * 256) * 256 := by
          have : (v.toNat % 256 * q + w.toNat / (256 ^ j * 256) * q * 256) * (256 ^ k * 256) =
              ((v.toNat % 256 * q + w.toNat / (256 ^ j * 256) * q * 256) * 256) * 256 ^ k := by
            ring
          rw [this, Nat.add_mul_div_right _ _ hpos]
        rw [hdiv1, Nat.add_mul_mod_self_right]
        -- Also w.toNat = w.toNat % 256^j + (w.toNat / 256^j) * 256^j
        have hwdecomp : w.toNat = w.toNat % 256 ^ j + (w.toNat / 256 ^ j * q * 256) * 256 ^ k := by
          have hdm := (Nat.div_add_mod w.toNat (256 ^ j)).symm
          calc w.toNat = 256 ^ j * (w.toNat / 256 ^ j) + w.toNat % 256 ^ j := hdm
            _ = w.toNat % 256 ^ j + (w.toNat / 256 ^ j * q * 256) * 256 ^ k := by rw [hq]; ring
        conv_rhs => rw [hwdecomp, Nat.add_mul_div_right _ _ hpos, Nat.add_mul_mod_self_right]
      · -- j < k: 256^(j+1) divides 256^k
        have hpos : 0 < 256 ^ k := by positivity
        have hdvd : 256 ^ j * 256 ∣ 256 ^ k := by
          refine ⟨256 ^ (k - (j + 1)), ?_⟩
          rw [← Nat.pow_succ, ← Nat.pow_add]
          congr 1; omega
        obtain ⟨q, hq⟩ := hdvd
        have hlow : w.toNat % 256 ^ j < 256 ^ j := Nat.mod_lt _ (by positivity)
        have hmid : v.toNat % 256 < 256 := Nat.mod_lt _ (by omega)
        have hsm : w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j < 256 ^ j * 256 := by
          calc w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j
              < 256 ^ j + v.toNat % 256 * 256 ^ j := by omega
            _ = (v.toNat % 256 + 1) * 256 ^ j := by ring
            _ ≤ 256 * 256 ^ j := Nat.mul_le_mul_right _ (by omega)
            _ = 256 ^ j * 256 := Nat.mul_comm _ _
        have h1 : (w.toNat % 256 ^ j + v.toNat % 256 * 256 ^ j +
            w.toNat / (256 ^ j * 256) * (256 ^ j * 256)) / (256 ^ j * 256) =
            w.toNat / (256 ^ j * 256) := by
          rw [Nat.add_mul_div_right _ _ (by positivity), Nat.div_eq_of_lt hsm, Nat.zero_add]
        rw [hq, ← Nat.div_div_eq_div_mul, h1, Nat.div_div_eq_div_mul]
  rw [hnew_byte i hi]
  dsimp only
  by_cases hik : i = a.toNat % 8
  · subst hik
    rw [ha_eq, if_pos rfl, if_pos rfl]
  · have hne : panByteAlignHOL a + BitVec.ofNat 64 i ≠ a := by
      intro hEq
      have hEq' : panByteAlignHOL a + BitVec.ofNat 64 i =
          panByteAlignHOL a + BitVec.ofNat 64 (a.toNat % 8) := hEq.trans ha_eq.symm
      have hsub := add_left_cancel hEq'
      have hnat := congrArg BitVec.toNat hsub
      simp only [BitVec.toNat_ofNat] at hnat
      have h1 : i < 2 ^ 64 := by omega
      have h2 : a.toNat % 8 < 2 ^ 64 := by omega
      rw [Nat.mod_eq_of_lt h1, Nat.mod_eq_of_lt h2] at hnat
      exact hik hnat
    rw [if_neg hne, if_neg hik, hword i hi]

/-- `HolByte.wordToBytes w false` agrees with `panWordToBytesHOL w false`. -/
theorem holWordToBytes_eq_panWordToBytes (w : BitVec 64) :
    HolByte.wordToBytes w false = panWordToBytesHOL w false := by
  change HolByte.wordToBytesAux 8 w false = panWordToBytesHOL w false
  simp only [HolByte.wordToBytesAux, panWordToBytesHOL, HolByte.getByte, HolByte.byteIndex,
    panGetByteHOL, List.range, List.range.loop, List.map, List.nil_append, List.cons_append]
  simp only [Bool.false_eq_true, ↓reduceIte, BitVec.toNat_ofNat]
  refine List.ext_getElem rfl ?_
  intro i hi1 hi2
  simp only [List.length_cons, List.length_nil] at hi1
  have hi : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 := by omega
  rcases hi with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  all_goals
    apply BitVec.eq_of_toNat_eq
    simp [BitVec.toNat_setWidth, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]

/-- `HolByte.wordToBytesAux 1 w false` agrees with `(panWordToBytesHOL w false).take 1`. -/
theorem holWordToBytesAux1_eq_take1 (w : BitVec 64) :
    HolByte.wordToBytesAux 1 w false = (panWordToBytesHOL w false).take 1 := by
  simp only [HolByte.wordToBytesAux, List.nil_append, panWordToBytesHOL,
    HolByte.getByte, HolByte.byteIndex, panGetByteHOL, List.range, List.range.loop,
    List.map, List.take]
  congr 1
  apply BitVec.eq_of_toNat_eq
  simp [BitVec.toNat_setWidth, UInt8.toNat_ofNat]

/-- `HolByte.setByte` agrees with `panSetByteHOL` at `width = 64`, `bigEndian = false`. -/
theorem holSetByte_eq_panSetByte (a : BitVec 64) (b : BitVec 8) (cell : BitVec 64) :
    HolByte.setByte a b cell false =
      panSetByteHOL a (BitVec.ofNat 64 b.toNat) cell false := by
  unfold HolByte.setByte HolByte.byteIndex panSetByteHOL
  simp only [Bool.false_eq_true, ↓reduceIte]
  apply BitVec.eq_of_getLsbD_eq
  intro k hk
  set j := a.toNat % 8
  have hj : j < 8 := Nat.mod_lt _ (by omega)
  have hb : b.toNat < 256 := b.isLt
  have hpow : 256 ^ j = 2 ^ (8 * j) := by rw [Nat.pow_mul]
  have hb64 : (BitVec.ofNat 64 b.toNat).toNat % 256 = b.toNat := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b.toNat < 2 ^ 64), Nat.mod_eq_of_lt hb]
  simp only [BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft, BitVec.getLsbD_setWidth,
    BitVec.getLsbD_ofNat]
  rw [hb64]
  have hhi := HolByte.wordSliceAlt_bit 64 (8 * j + 8) cell ⟨k, hk⟩
  have hlo := HolByte.wordSliceAlt_bit (8 * j) 0 cell ⟨k, hk⟩
  dsimp only at hhi hlo
  rw [hhi, hlo]
  have h1 : (cell.toNat % 256 ^ j + b.toNat * 256 ^ j +
      cell.toNat / (256 ^ j * 256) * (256 ^ j * 256)).testBit k =
      if 8 * j ≤ k ∧ k < 8 * j + 8 then b.toNat.testBit (k - 8 * j)
      else cell.toNat.testBit k := by
    have hpow1 : 256 ^ j = 2 ^ (8 * j) := hpow
    have hpow2 : 256 ^ j * 256 = 2 ^ (8 * j + 8) := by
      rw [hpow1, show (256 : Nat) = 2 ^ 8 from by decide, ← Nat.pow_add]
    rw [hpow2, hpow1]
    have hlow : cell.toNat % 2 ^ (8 * j) < 2 ^ (8 * j) := Nat.mod_lt _ (by positivity)
    have hsm : cell.toNat % 2 ^ (8 * j) + b.toNat * 2 ^ (8 * j) < 2 ^ (8 * j + 8) := by
      rw [Nat.pow_add, show (2 : Nat) ^ 8 = 256 from by decide]
      calc cell.toNat % 2 ^ (8 * j) + b.toNat * 2 ^ (8 * j)
          < 2 ^ (8 * j) + b.toNat * 2 ^ (8 * j) := by omega
        _ = (b.toNat + 1) * 2 ^ (8 * j) := by ring
        _ ≤ 256 * 2 ^ (8 * j) := Nat.mul_le_mul_right _ (by omega)
        _ = 2 ^ (8 * j) * 256 := Nat.mul_comm _ _
    rw [show cell.toNat / 2 ^ (8 * j + 8) * 2 ^ (8 * j + 8) =
        (cell.toNat / 2 ^ (8 * j + 8)) <<< (8 * j + 8) from by rw [Nat.shiftLeft_eq]]
    rw [Nat.add_comm _ ((cell.toNat / 2 ^ (8 * j + 8)) <<< (8 * j + 8)),
      Nat.shiftLeft_add_eq_or_of_lt hsm, Nat.testBit_or, Nat.testBit_shiftLeft]
    rw [show b.toNat * 2 ^ (8 * j) = b.toNat <<< (8 * j) from by rw [Nat.shiftLeft_eq]]
    rw [Nat.add_comm _ (b.toNat <<< (8 * j)),
      Nat.shiftLeft_add_eq_or_of_lt hlow, Nat.testBit_or, Nat.testBit_shiftLeft]
    rw [Nat.testBit_mod_two_pow, Nat.testBit_div_two_pow]
    by_cases hge : 8 * j + 8 ≤ k
    · have h1' : ¬ (k < 8 * j) := by omega
      have h2' : ¬ (8 * j ≤ k ∧ k < 8 * j + 8) := by omega
      have h3' : b.toNat.testBit (k - 8 * j) = false :=
        Nat.testBit_lt_two_pow (lt_of_lt_of_le hb
          (Nat.pow_le_pow_right (by omega : 0 < 2) (by omega : 8 ≤ k - 8 * j)))
      simp [hge, h1', h2', h3', show 8 * j + 8 + (k - (8 * j + 8)) = k by omega]
    · by_cases hlo' : 8 * j ≤ k
      · have h1' : ¬ (k < 8 * j) := by omega
        have h2' : 8 * j ≤ k ∧ k < 8 * j + 8 := ⟨hlo', by omega⟩
        simp [hge, hlo', h1', h2']
      · have h1' : k < 8 * j := by omega
        simp [hge, hlo', h1']
  rw [h1]
  by_cases hge : 8 * j + 8 ≤ k
  · have hb_false : b.getLsbD (k - 8 * j) = false :=
      BitVec.getLsbD_of_ge b (k - 8 * j) (by omega)
    simp [hk, hge, show ¬(k < 8 * j) by omega, show ¬(8 * j ≤ k ∧ k < 8 * j + 8) by omega,
      hb_false, BitVec.getElem_eq_testBit_toNat]
  · by_cases hlo' : 8 * j ≤ k
    · have hsub : k - 8 * j < 8 := by omega
      simp [hk, hge, hlo', show ¬(k < 8 * j) by omega, show k - 8 * j < 64 by omega,
        show 8 * j ≤ k ∧ k < 8 * j + 8 by omega]
      rfl
    · simp [hk, hge, hlo', show k < 8 * j by omega, BitVec.getElem_eq_testBit_toNat]

/-- `HolByte.wordOfBytes false a bs` agrees with `panWordOfBytesHOL false a bs`. -/
theorem holWordOfBytes_eq_panWordOfBytes (a : BitVec 64) (bs : List (BitVec 8)) :
    HolByte.wordOfBytes false a bs = panWordOfBytesHOL false a bs := by
  induction bs generalizing a with
  | nil => rfl
  | cons b rest ih =>
    simp only [HolByte.wordOfBytes, panWordOfBytesHOL, ih (a + 1)]
    exact holSetByte_eq_panSetByte a b _

end InitECandidate.Solver.PanDirect
