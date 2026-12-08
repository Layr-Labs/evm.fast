import InitECandidate.Solver.Improvements.BuilderTableLocalFacts
import InitECandidate.Solver.MemSafe.CsrCost.Span

/-! Read the table's actual count and use the existing live allocation span. -/

set_option autoImplicit false
set_option maxRecDepth 100000

namespace BuilderHeapCount
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ExpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv (CNT)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Hooks

abbrev cap : Nat := 4127616

abbrev accountCap : Nat := CsrCost.Span.packedCap 20
abbrev storageCap : Nat := CsrCost.Span.packedCap 32

theorem load_count_word {σ : Type} {s : State σ} {base : BitVec 64}
    {table : ExpHOL 64} {v : ValueHOL 64}
    (ht : ev s table = some (.val (.word base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    v = .val (.word (rd s.memory (base + BitVec.ofNat 64 24))) := by
  obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv
  rw [ev_add2 ht (ev_const (s := s) (24 : BitVec 64))] at hw
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
  subst w
  exact congrArg ValueHOL.val (mem_rd s.memory (base + BitVec.ofNat 64 24))

theorem count_load_value {σ : Type} {s : State σ} {o : Obj}
    {table : ExpHOL 64} {v : ValueHOL 64} {limit : Nat}
    (hcount : CNT s.memory o.base ≤ limit)
    (ht : ev s table = some (.val (.word o.base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ limit :=
  ⟨_, load_count_word ht hv, hcount⟩

theorem count_load {σ : Type} {Γ : Gam} {s : State σ} {o : Obj}
    {table : ExpHOL 64} {v : ValueHOL 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ)
    (hkind : hkOf o.ty = .tab)
    (ht : ev s table = some (.val (.word o.base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ cap :=
  count_load_value (CsrCost.Span.g_table_count_live_span htabHooks_guestR hG ho hkind) ht hv

theorem count_load_packed {σ : Type} {Γ : Gam} {s : State σ} {o : Obj} {keyLen : Nat}
    {table : ExpHOL 64} {v : ValueHOL 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ) (hkind : hkOf o.ty = .tab)
    (hkey : htKL o.ty = keyLen) (hkeyPos : 0 < keyLen) (hkeyLt : keyLen < 2 ^ 64)
    (ht : ev s table = some (.val (.word o.base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ CsrCost.Span.packedCap keyLen :=
  count_load_value
    (CsrCost.Span.g_table_count_packed_span htabHooks_guestR hG ho hkind hkey hkeyPos hkeyLt) ht hv

#print axioms count_load
#print axioms count_load_packed
end BuilderHeapCount
