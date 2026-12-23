import InitECandidate.Solver.PanDirect.Compiler

/-!
# Admission Proof for `PanDirect.mkSubmission`

Proves `(mkSubmission decls K).Admitted` once and for all, given only that
the compiled byte length sits in `(536, codeSizeLimit]`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Pancake.PanLang

set_option autoImplicit false
set_option maxRecDepth 100000

/-- Concrete 5-element FFI entry PC list of any `mkSubmission`. -/
theorem mkSubmission_ffiEntryPcs (decls : List (DeclHOL 64)) (K : NatE) :
    (mkSubmission decls K).machineConfig.ffiEntryPcs =
      [ BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (3 * ffiOffset),
        BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (4 * ffiOffset),
        BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0,
        BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8,
        BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16 ] := by
  rfl

theorem mkSubmission_haltPc (decls : List (DeclHOL 64)) (K : NatE) :
    (mkSubmission decls K).machineConfig.haltPc =
      BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 ffiOffset := rfl

theorem mkSubmission_ccachePc (decls : List (DeclHOL 64)) (K : NatE) :
    (mkSubmission decls K).machineConfig.ccachePc =
      BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (2 * ffiOffset) := rfl

/-- Universal admission theorem for `PanDirect.mkSubmission`. -/
theorem mkSubmission_admitted (decls : List (DeclHOL 64)) (K : NatE)
    (hlo : bootstrapAnchorPc + 24 < initialPc + (compileProgramBytes decls).length)
    (hhi : (compileProgramBytes decls).length ≤ codeSizeLimit) :
    (mkSubmission decls K).Admitted where
  code_nonempty := by
    change 0 < (compileProgramBytes decls).length
    have h1 : initialPc < bootstrapAnchorPc + 24 := by decide
    omega
  code_limit := hhi
  anchor_lower := by
    change initialPc + ffiOffset * (2 + 2) < bootstrapAnchorPc
    decide
  anchor_upper := by
    change bootstrapAnchorPc < initialPc + (compileProgramBytes decls).length
    omega
  anchor_aligned := by
    change holAligned 2 (BitVec.ofNat 64 bootstrapAnchorPc) = true
    decide
  name_boundary := by
    change ffiNameBoundaryValid directFfiNames 2
    decide
  metadata_length := rfl
  ordinary_slots_loaded := by
    intro i
    rcases i with ⟨v, hv⟩
    change v < 2 + 2 at hv
    change initialPc < (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (v + 1))).toNat ∧
      (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (v + 1))).toNat <
        initialPc + (compileProgramBytes decls).length
    have hv4 : v = 0 ∨ v = 1 ∨ v = 2 ∨ v = 3 := by omega
    rcases hv4 with rfl | rfl | rfl | rfl
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (0 + 1))).toNat < bootstrapAnchorPc := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (1 + 1))).toNat < bootstrapAnchorPc := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (2 + 1))).toNat < bootstrapAnchorPc := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (3 + 1))).toNat < bootstrapAnchorPc := by { decide }; omega⟩
  mmio_valid := by
    intro i hi
    rcases i with ⟨v, hv⟩
    change v < 5 at hv
    change 2 ≤ v at hi
    change mmioRecordValid (BitVec.ofNat 64 bootstrapAnchorPc) 2 directMmioExtra v = true
    have hv3 : v = 2 ∨ v = 3 ∨ v = 4 := by omega
    rcases hv3 with rfl | rfl | rfl <;> decide
  entry_distinct := by
    rw [mkSubmission_ffiEntryPcs]
    decide
  entry_loaded := by
    intro a ha
    rw [mkSubmission_ffiEntryPcs] at ha
    change initialPc < a.toNat ∧ a.toNat < initialPc + (compileProgramBytes decls).length
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl | rfl
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (3 * ffiOffset)).toNat ≤ bootstrapAnchorPc + 16 := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (4 * ffiOffset)).toNat ≤ bootstrapAnchorPc + 16 := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0).toNat ≤ bootstrapAnchorPc + 16 := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8).toNat ≤ bootstrapAnchorPc + 16 := by { decide }; omega⟩
    · exact ⟨by decide, by have : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16).toNat ≤ bootstrapAnchorPc + 16 := by { decide }; omega⟩
  entry_aligned := by
    intro a ha
    rw [mkSubmission_ffiEntryPcs] at ha
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl | rfl <;> decide
  entry_dispatch_separate := by
    intro a ha
    rw [mkSubmission_ffiEntryPcs] at ha
    rw [mkSubmission_haltPc, mkSubmission_ccachePc]
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl | rfl <;> decide
  mmio_program := by
    intro rec hrec
    change rec ∈ directMmioExtra at hrec
    simp only [directMmioExtra, List.mem_cons, List.not_mem_nil, or_false] at hrec
    rcases hrec with rfl | rfl | rfl
    · refine ⟨⟨Or.inl (by change initialPc ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0).toNat ∧
          (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0).toNat < initialPc + codeSizeLimit; decide),
        by change ¬ submissionSharedDomain (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0); unfold submissionSharedDomain; decide⟩, ?_⟩
      intro i hi
      change i < 2 + 2 at hi
      change BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0 ≠ BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))
      have hi4 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
      rcases hi4 with rfl | rfl | rfl | rfl <;> decide
    · refine ⟨⟨Or.inl (by change initialPc ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8).toNat ∧
          (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8).toNat < initialPc + codeSizeLimit; decide),
        by change ¬ submissionSharedDomain (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8); unfold submissionSharedDomain; decide⟩, ?_⟩
      intro i hi
      change i < 2 + 2 at hi
      change BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8 ≠ BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))
      have hi4 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
      rcases hi4 with rfl | rfl | rfl | rfl <;> decide
    · refine ⟨⟨Or.inl (by change initialPc ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16).toNat ∧
          (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16).toNat < initialPc + codeSizeLimit; decide),
        by change ¬ submissionSharedDomain (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16); unfold submissionSharedDomain; decide⟩, ?_⟩
      intro i hi
      change i < 2 + 2 at hi
      change BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16 ≠ BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))
      have hi4 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
      rcases hi4 with rfl | rfl | rfl | rfl <;> decide
  exit_loaded := by
    intro rec hrec
    change rec ∈ directMmioExtra at hrec
    simp only [directMmioExtra, List.mem_cons, List.not_mem_nil, or_false] at hrec
    rcases hrec with rfl | rfl | rfl
    · change bootstrapAnchorPc + 4 < initialPc + (compileProgramBytes decls).length; omega
    · change bootstrapAnchorPc + 12 < initialPc + (compileProgramBytes decls).length; omega
    · change bootstrapAnchorPc + 20 < initialPc + (compileProgramBytes decls).length; omega
  layout_bound := by
    change (compileProgramBytes decls).length + ffiOffset * (2 + 3) < 2 ^ 64
    simp only [codeSizeLimit, ffiOffset] at hhi ⊢
    omega

/-- Any address strictly below `bootstrapAnchorPc - 4 * ffiOffset` or at/above
`bootstrapAnchorPc + 24` is disjoint from all `ffiEntryPcs`. -/
theorem ffiEntryPcsDisjoint_of_range (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (len : Nat)
    (h : st.pc.toNat + len ≤ bootstrapAnchorPc - 4 * ffiOffset ∨
         (bootstrapAnchorPc + 24 ≤ st.pc.toNat ∧ st.pc.toNat + len < 2 ^ 64)) :
    Flapjack.Compiler.Backend.Semantics.TargetProps.ffiEntryPcsDisjoint
      (mkSubmission decls K).machineConfig st len := by
  intro addr ⟨hin, off, hoff, heq⟩
  rw [mkSubmission_ffiEntryPcs] at hin
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hin
  have hanch : bootstrapAnchorPc = 0x80000200 := rfl
  have hffi : ffiOffset = 16 := rfl
  have hadd : (st.pc + BitVec.ofNat 64 off).toNat = st.pc.toNat + off := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    have hlt1 : off < 2 ^ 64 := by
      rcases h with h1 | ⟨_, h2⟩ <;> omega
    rw [Nat.mod_eq_of_lt hlt1]
    have hlt2 : st.pc.toNat + off < 2 ^ 64 := by
      rcases h with h1 | ⟨_, h2⟩ <;> omega
    exact Nat.mod_eq_of_lt hlt2
  have hnat : addr.toNat = st.pc.toNat + off := by rw [heq, hadd]
  rcases hin with h1 | h1 | h1 | h1 | h1 <;> rw [h1] at hnat
  · have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤ (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (3 * ffiOffset)).toNat := by decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (3 * ffiOffset)).toNat < bootstrapAnchorPc + 24 := by decide
    omega
  · have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤ (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (4 * ffiOffset)).toNat := by decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (4 * ffiOffset)).toNat < bootstrapAnchorPc + 24 := by decide
    omega
  · have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0).toNat := by decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 0).toNat < bootstrapAnchorPc + 24 := by decide
    omega
  · have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8).toNat := by decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 8).toNat < bootstrapAnchorPc + 24 := by decide
    omega
  · have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤ (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16).toNat := by decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc + BitVec.ofNat 64 16).toNat < bootstrapAnchorPc + 24 := by decide
    omega

end InitECandidate.Solver.PanDirect
