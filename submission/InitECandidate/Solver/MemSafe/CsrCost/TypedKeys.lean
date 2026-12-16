import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.MemSafe.Aw.KeyCount

/-! Pass the actual header count to each of the two BAL encoder loops. -/
set_option autoImplicit false
set_option maxHeartbeats 2000000

namespace InitECandidate.Solver.MemSafe.PackedKeys
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.MemSafe.Hooks
variable {σ : Type} {a : AwE σ} {H : Hooks σ}

def BoundedCount (v : ValueHOL 64) (limit : Nat) : Prop :=
  ∀ O N : BitVec 64, v = .rStruct [.val (.word O), .val (.word N)] → N.toNat ≤ limit

theorem typed_count {t : State σ} {T : BitVec 64} {v : ValueHOL 64} {th : Nat}
    (hH : HtabEntries.HtabHooks H)
    (convertG : ∀ {Γ : Gam} {s : State σ}, G a.C a.H Γ s → G guestC H Γ s)
    (hinv : AwInv a t) (hf : Fits a.Γ0 (.ptr th) T)
    (hty : th = tHTd20 ∨ th = tHTl32 ∨ th = tHTh32) (hr : CountResult t T v) :
    BoundedCount v (if th = tHTd20 then BuilderHeapCountFast.cap20 else BuilderHeapCountFast.cap32) := by
  intro O N hv
  obtain ⟨out, hret⟩ := hr
  rw [hv] at hret
  cases hret
  obtain ⟨Γ, _, hG, _, hE, _⟩ := hinv
  obtain ⟨o, ho, hb, ht⟩ := hf
  obtain ⟨o', ho', hb', ht', _⟩ := hE o ho
  have htype := ht'.trans ht
  have htab : hkOf o'.ty = .tab := by
    rw [htype]
    rcases hty with rfl | rfl | rfl <;> decide
  have hreg : (guestC.ty o'.ty).region = .heap := by
    rw [htype]
    rcases hty with rfl | rfl | rfl <;> rfl
  rw [← hb, ← hb']
  rcases hty with rfl | rfl | rfl
  · exact BuilderHeapCountFast.g_table_count_heap20 hH (convertG hG) ho' htab hreg
      (by rw [htype]; decide)
  · exact BuilderHeapCountFast.g_table_count_heap32 hH (convertG hG) ho' htab hreg
      (by rw [htype]; decide)
  · exact BuilderHeapCountFast.g_table_count_heap32 hH (convertG hG) ho' htab hreg
      (by rw [htype]; decide)

variable {Ret : List (ValueHOL 64) → ValueHOL 64 → State σ → Prop}

theorem account_keys (hH : HtabEntries.HtabHooks H)
    (convertG : ∀ {Γ : Gam} {s : State σ}, G a.C a.H Γ s → G guestC H Γ s)
    (h : ASp a guestCtx (nm "htab_keys")
      (fun vs s => ∃ T : BitVec 64, vs = [.val (.word T)] ∧
        Fits a.Γ0 (.ptr tHTd20) T ∧ s.memaddrs = guestCtx.memaddrs) Ret) :
    ASp a guestCtx (nm "htab_keys")
      (fun vs s => ∃ T : BitVec 64, vs = [.val (.word T)] ∧
        Fits a.Γ0 (.ptr tHTd20) T ∧ s.memaddrs = guestCtx.memaddrs)
      (fun vs v st => Ret vs v st ∧ BoundedCount v BuilderHeapCountFast.cap20) := by
  intro vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨hpost, hret⟩ := h vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨T, he, hf, _⟩ := hpre
  exact ⟨hpost, hret, typed_count hH convertG hi hf (.inl rfl)
    (htab_count_result vs body callee rs hl s hs hloc r hr T v he hv)⟩

theorem raw_keys (hH : HtabEntries.HtabHooks H)
    (convertG : ∀ {Γ : Gam} {s : State σ}, G a.C a.H Γ s → G guestC H Γ s)
    (h : ASp a guestCtx (nm "htab_keys")
      (fun vs s => ∃ T : BitVec 64, vs = [.val (.word T)] ∧
        Fits a.Γ0 (.ptr tHTh32) T ∧ s.memaddrs = guestCtx.memaddrs) Ret) :
    ASp a guestCtx (nm "htab_keys")
      (fun vs s => ∃ T : BitVec 64, vs = [.val (.word T)] ∧
        Fits a.Γ0 (.ptr tHTh32) T ∧ s.memaddrs = guestCtx.memaddrs)
      (fun vs v st => Ret vs v st ∧ BoundedCount v BuilderHeapCountFast.cap32) := by
  intro vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨hpost, hret⟩ := h vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨T, he, hf, _⟩ := hpre
  exact ⟨hpost, hret, typed_count hH convertG hi hf (.inr (.inr rfl))
    (htab_count_result vs body callee rs hl s hs hloc r hr T v he hv)⟩

theorem slot_keys (hH : HtabEntries.HtabHooks H)
    (convertG : ∀ {Γ : Gam} {s : State σ}, G a.C a.H Γ s → G guestC H Γ s)
    (h : ASp a guestCtx (nm "sorted_keys32")
      (fun vs s => ∃ T Tm : BitVec 64, vs = [.val (.word T), .val (.word Tm)] ∧
        Fits a.Γ0 (.ptr tHTl32) T ∧ s.memaddrs = guestCtx.memaddrs) Ret) :
    ASp a guestCtx (nm "sorted_keys32")
      (fun vs s => ∃ T Tm : BitVec 64, vs = [.val (.word T), .val (.word Tm)] ∧
        Fits a.Γ0 (.ptr tHTl32) T ∧ s.memaddrs = guestCtx.memaddrs)
      (fun vs v st => Ret vs v st ∧ BoundedCount v BuilderHeapCountFast.cap32) := by
  intro vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨hpost, hret⟩ := h vs body callee rs hl s hs hloc r hr hi hpre v hv
  obtain ⟨T, tmp, he, hf, _⟩ := hpre
  exact ⟨hpost, hret, typed_count hH convertG hi hf (.inr (.inl rfl))
    (sorted_count_result vs body callee rs hl s hs hloc r hr T _ v he hv)⟩

#print axioms account_keys
#print axioms raw_keys
#print axioms slot_keys
end InitECandidate.Solver.MemSafe.PackedKeys
