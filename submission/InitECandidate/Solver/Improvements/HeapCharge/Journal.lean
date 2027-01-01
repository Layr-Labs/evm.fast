import InitECandidate.Solver.MemSafe.Eb.Final

/-! The 524,288-entry journal allocated by state_init is live across every transaction.
Its reservation survives both type-environment extension and heap-only filtering. -/

set_option autoImplicit false
set_option maxRecDepth 100000

namespace InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

def HasJournal (Γ : Gam) : Prop :=
  ∃ j ∈ Γ, j.ty = tJOURNAL ∧ 16777216 ≤ j.size

theorem HasJournal.ext {Γ Γ' : Gam} (h : HasJournal Γ) (ex : Ext Γ Γ') : HasJournal Γ' := by
  obtain ⟨j, hj, ht, hn⟩ := h
  obtain ⟨u, hu, -, hut, hun⟩ := ex j hj
  exact ⟨u, hu, hut.trans ht, hn.trans hun⟩

theorem journal_keep : KeepTy tJOURNAL := by unfold KeepTy ScratchOwn; decide

theorem HasJournal.keep {Γ : Gam} (h : HasJournal Γ) : HasJournal (keepG Γ) := by
  obtain ⟨j, hj, ht, hn⟩ := h
  exact ⟨j, mem_keepG.mpr ⟨hj, ht ▸ journal_keep⟩, ht, hn⟩

def JournalRun (E : EbE σ) (S : FS) : Prop :=
  ∀ {Γ p u}, EbRun E.Γ0 E.s0 E.p0 Γ u p → HoldsAll E.p0 Γ p u S → HasJournal Γ

def EbReserved (vs : List (ValueHOL 64)) (s : State σ) (Γ : Gam) (p : Ptrs) : Prop :=
  HasJournal Γ ∧ EbPre vs s Γ p

end InitECandidate.Solver.MemSafe.Eb
