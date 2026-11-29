import InitECandidate.Solver.Vbal.Mw
import InitECandidate.Solver.Spec.HoareExt
import InitECandidate.Solver.Spec.Inv.HtabCode
import InitECandidate.Solver.Spec.Exec

/-!
# `htab_item`: a returning call with an ordinal below the count loaded its order slot

`htab_item(t, o)` returns early when `o >=+ count(t)`; otherwise it loads `order(t) + o * 8`. So a
returning call with `o < count(t)` (as words of the entry memory) mapped that address.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Vbal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def itBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "ordinal")) (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 24)]))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (ProgHOL.dec (nm "leaf") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 48)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "ordinal"), (cw 8)]])) (ProgHOL.dec (nm "stride") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 8)])) (ProgHOL.dec (nm "keyp") .one (ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 32)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "leaf"), ExpHOL.var .local (nm "stride")]]) (ProgHOL.dec (nm "val") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 40)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "leaf"), (cw 32)], (cw 8)])) (ProgHOL.return (ExpHOL.rstruct [(cw 1), ExpHOL.var .local (nm "keyp"), ExpHOL.var .local (nm "val")]))))))

def itParams : List (MlS × ShapeHOL) := [((nm "t"), ShapeHOL.one), ((nm "ordinal"), ShapeHOL.one)]

theorem code_item : guestCode (nm "htab_item") = some (itParams, itBody, .comb [.one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_htab_item = (nm "htab_item", itParams, itBody, .comb [.one, .one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 143) (by decide)) ⟨_, rfl⟩ h

/-- The hit fact of a returning call, about the entry memory. -/
def ItemHit (X : Ctx 64) (vs : List (ValueHOL 64)) (M : BitVec 64 → HolWordLab 64) : Prop :=
  ∀ T O C : BitVec 64, vs = [.val (.word T), .val (.word O)] → M (T + BitVec.ofNat 64 24) = .word C →
    O.toNat < C.toNat → ∃ B, M (T + BitVec.ofNat 64 48) = .word B ∧ X.memaddrs (B + O * BitVec.ofNat 64 8)

theorem ev_ld_word {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {A W : BitVec 64}
    (ha : ev s a = some (.val (.word A))) (h : ev s (.load .one a) = some (.val (.word W))) :
    s.memory A = .word W ∧ s.memaddrs A := by
  obtain ⟨w, hw, hm, hv⟩ := ev_load_one h
  rw [ha] at hw
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
  subst hw
  simp only [ValueHOL.val.injEq] at hv
  exact ⟨hv.symm, hm⟩

theorem ev_lv {s : PanSemStateFiniteExact 64 σ} {x : MlS} {w : BitVec 64}
    (h : s.locals.lookup x = some (.val (.word w))) : ev s (.var .local x) = some (.val (.word w)) := h

theorem item_body (T O C : BitVec 64) (M : BitVec 64 → HolWordLab 64) :
    Hoare σ X (fun s => s.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s.locals.lookup (nm "ordinal") = some (.val (.word O)) ∧
      s.memory (T + BitVec.ofNat 64 24) = .word C ∧ s.memory = M) itBody
      (fun r _ => ∀ v, r = some (.returned v) → O.toNat < C.toNat →
        ∃ B, M (T + BitVec.ofNat 64 48) = .word B ∧ X.memaddrs (B + O * BitVec.ofNat 64 8)) := by
  unfold itBody
  refine hoare_seq (R := fun r t => (r = none → t.locals.lookup (nm "t") = some (.val (.word T)) ∧
      t.locals.lookup (nm "ordinal") = some (.val (.word O)) ∧ t.memory (T + BitVec.ofNat 64 24) = .word C ∧
      t.memory = M ∧ O.toNat < C.toNat) ∧ (r ≠ none → ¬ O.toNat < C.toNat)) ?_ ?_ ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_return fun s _ ⟨⟨hT, hO, hC, hB⟩, w, hw, hne⟩ v _ =>
        ⟨fun h => (by cases h), fun _ => ?_⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
      rw [ev_lv hO] at hx
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx
      subst hx
      have hA := ev_add2 (ev_lv hT) (ev_cw s 24)
      have hm := (ev_ld_word hA hy).1
      rw [hC] at hm
      simp only [HolWordLab.word.injEq] at hm
      subst hm
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      intro hlt
      apply hne
      rw [hxy]
      simp [wordCmpHOL, BitVec.lt_def, hlt]
    · refine hoare_skip fun s _ ⟨⟨hT, hO, hC, hB⟩, hw⟩ =>
        ⟨fun _ => ⟨hT, hO, hC, hB, ?_⟩, fun h => absurd rfl h⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
      rw [ev_lv hO] at hx
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx
      subst hx
      have hA := ev_add2 (ev_lv hT) (ev_cw s 24)
      have hm := (ev_ld_word hA hy).1
      rw [hC] at hm
      simp only [HolWordLab.word.injEq] at hm
      subst hm
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      by_contra hge
      have : wordCmpHOL .notLower O C = true := by
        simp [wordCmpHOL, BitVec.lt_def]; omega
      rw [this] at hxy
      simp at hxy
  · intro r t _ hr _ hR v hv hlt
    exact absurd hlt (hR.2 hr)
  · refine hoare_dec fun s hs hR v hv _ => ?_
    obtain ⟨hT, hO, hC, hMM, hlt⟩ := hR.1 rfl
    obtain ⟨w, hw, hmw, -⟩ := ev_load_one hv
    obtain ⟨x, y, hx, hy, hxy⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
    have hA := ev_add2 (ev_lv hT) (ev_cw s 48)
    have hm := ev_ld_word hA hx
    obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
    rw [ev_lv hO] at ha
    rw [ev_cw] at hb
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha hb hab hxy
    subst ha hb
    have hw' : w = x + O * BitVec.ofNat 64 8 := by rw [hxy, hab]
    have hit : ∃ B, M (T + BitVec.ofNat 64 48) = .word B ∧ X.memaddrs (B + O * BitVec.ofNat 64 8) :=
      ⟨x, by rw [← hMM]; exact hm.1, by rw [← hw', ← hs.2.1]; exact hmw⟩
    intro t _ _ _ v' _ _
    exact hit

theorem item_spec (hCode : X.code.lookup = guestCode) :
    FunSpec σ X (nm "htab_item") (fun vs s r _ => ∀ v, r = .returned v → ItemHit X vs s.memory) := by
  intro vs body callee rs hl s hs hloc r hr v hrv T O C hvs hC hlt
  rw [hCode] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, h2⟩ := lookupCode_two code_item (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  exact item_body (X := X) T O C s.memory s hs ⟨by rw [hloc]; exact h1, by rw [hloc]; exact h2, hC, rfl⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv]) hlt

end InitECandidate.Solver.Vbal
