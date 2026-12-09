import InitECandidate.Solver.Compiler.CrepToLoop.Basic
import Flapjack.Pancake.CrepArith

/-!
# `crep_arith$simp_prog` does not increase `csize`

`esize_simp`, `csize_simp`: the arithmetic simplifier applied before crep → loop
(`crepSimpProgHOL`, `crep_arithScript.sml:83-105`) never increases the node counts. So a code
bound on the original crep code is a code bound on the simplified code that crep → loop
actually compiles.
-/

namespace InitECandidate.Solver.Compiler.CrepToLoop

open Flapjack

set_option autoImplicit false

variable {width : Nat} [NeZero width]

theorem esize_mulConst (e : CrepExpHOL width) (c : BitVec width) :
    esize (crepMulConstHOL e c) ≤ esize e := by
  unfold crepMulConstHOL
  split
  · simp [esize]
  · split
    · omega
    · split <;> simp [esize, esizeL]

theorem esize_eq_zero_of_destConst {e : CrepExpHOL width} {c : BitVec width}
    (h : crepDestConstHOL e = some c) : esize e = 0 := by
  cases e <;> simp [crepDestConstHOL] at h
  simp [esize]

mutual
theorem esize_simp : ∀ e : CrepExpHOL width, esize (crepSimpExpHOL e) ≤ esize e
  | .crepOp op es => by
      have ih := esizeL_map_simp es
      by_cases hshape : ∃ a b, es = [a, b]
      · obtain ⟨a, b, rfl⟩ := hshape
        cases op
        rw [crepSimpExpHOL.eq_1 [a, b] (crepSimpExpHOL a) (crepSimpExpHOL b) (by simp)]
        simp only [List.map_cons, List.map_nil, esizeL] at ih
        cases h1 : crepDestConstHOL (crepSimpExpHOL a) <;>
          cases h2 : crepDestConstHOL (crepSimpExpHOL b)
        · simp only [esize, esizeL, List.map_cons, List.map_nil]; omega
        · have := esize_mulConst (crepSimpExpHOL a) ‹BitVec width›
          have := esize_eq_zero_of_destConst h2
          simp only [esize, esizeL] <;> omega
        · have := esize_mulConst (crepSimpExpHOL b) ‹BitVec width›
          have := esize_eq_zero_of_destConst h1
          simp only [esize, esizeL] <;> omega
        · simp only [esize, esizeL] <;> omega
      · rw [crepSimpExpHOL.eq_2 es op (by
          intro first second _ h
          apply hshape
          rcases es with _ | ⟨a, _ | ⟨b, _ | ⟨c, rest⟩⟩⟩ <;> simp at h
          exact ⟨a, b, rfl⟩)]
        simp only [esize]; omega
  | .load a => by
      have := esize_simp a; rw [crepSimpExpHOL]; simp only [esize]; omega
  | .load32 a => by
      have := esize_simp a; rw [crepSimpExpHOL]; simp only [esize]; omega
  | .loadByte a => by
      have := esize_simp a; rw [crepSimpExpHOL]; simp only [esize]; omega
  | .op o es => by
      have := esizeL_map_simp es; rw [crepSimpExpHOL]; simp only [esize]; omega
  | .cmp o a b => by
      have := esize_simp a; have := esize_simp b
      rw [crepSimpExpHOL]; simp only [esize]; omega
  | .shift o a b => by
      have := esize_simp a; have := esize_simp b
      rw [crepSimpExpHOL]; simp only [esize]; omega
  | .const _ => by rw [crepSimpExpHOL] <;> simp
  | .var _ => by rw [crepSimpExpHOL] <;> simp
  | .loadGlob _ => by rw [crepSimpExpHOL] <;> simp
  | .baseAddr => by rw [crepSimpExpHOL] <;> simp
  | .topAddr => by rw [crepSimpExpHOL] <;> simp
termination_by e => sizeOf e

theorem esizeL_map_simp : ∀ es : List (CrepExpHOL width),
    esizeL (es.map crepSimpExpHOL) ≤ esizeL es
  | [] => by simp [esizeL]
  | e :: es => by
      have := esize_simp e; have := esizeL_map_simp es
      simp only [List.map_cons, esizeL]; omega
termination_by es => sizeOf es
end

theorem csize3_simp : ∀ p : CrepProgHOL width,
    (csize3 (crepSimpProgHOL p)).1 = (csize3 p).1 ∧
    (csize3 (crepSimpProgHOL p)).2.1 ≤ (csize3 p).2.1 ∧
    (csize3 (crepSimpProgHOL p)).2.2 ≤ (csize3 p).2.2
  | .dec _ e b => by
      have he := esize_simp e; have ⟨h1, h2, h3⟩ := csize3_simp b
      rw [crepSimpProgHOL]; simp only [csize3, h1]
      cases (csize3 b).1 <;> simp <;> omega
  | .assign _ e => by
      have := esize_simp e; rw [crepSimpProgHOL]; simp [csize3]; omega
  | .store a v => by
      have := esize_simp a; have := esize_simp v
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .store32 a v => by
      have := esize_simp a; have := esize_simp v
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .storeByte a v => by
      have := esize_simp a; have := esize_simp v
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .storeGlob _ e => by
      have := esize_simp e; rw [crepSimpProgHOL]; simp [csize3]; omega
  | .seq a b => by
      have ⟨ha1, ha2, ha3⟩ := csize3_simp a; have ⟨hb1, hb2, hb3⟩ := csize3_simp b
      rw [crepSimpProgHOL]; simp only [csize3, ha1, hb1]
      cases (csize3 a).1 <;> cases (csize3 b).1 <;> simp <;> omega
  | .ite e a b => by
      have := esize_simp e
      have ⟨ha1, ha2, ha3⟩ := csize3_simp a; have ⟨hb1, hb2, hb3⟩ := csize3_simp b
      rw [crepSimpProgHOL]; simp only [csize3, ha1, hb1]
      cases (csize3 a).1 <;> cases (csize3 b).1 <;> simp <;> omega
  | .while e b => by
      have := esize_simp e; have ⟨_, hb2, hb3⟩ := csize3_simp b
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .call none f args => by
      have := esizeL_map_simp args
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .call (some (r, none)) f args => by
      have := esizeL_map_simp args
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .call (some (r, some (x, h))) f args => by
      have := esizeL_map_simp args; have ⟨_, hh2, hh3⟩ := csize3_simp h
      rw [crepSimpProgHOL]; simp [csize3]; omega
  | .return es => by
      have := esizeL_map_simp es; rw [crepSimpProgHOL]; simp [csize3]; omega
  | .shMem _ _ e => by
      have := esize_simp e; rw [crepSimpProgHOL]; simp [csize3]; omega
  | .skip => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .primitive _ _ _ => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .break _ => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .continue _ => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .extCall _ _ _ _ _ => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .raise _ => by rw [crepSimpProgHOL] <;> simp [csize3]
  | .tick => by rw [crepSimpProgHOL] <;> simp [csize3]
termination_by p => sizeOf p

theorem csize_simp (p : CrepProgHOL width) : csize (crepSimpProgHOL p) ≤ csize p := by
  have ⟨_, h2, h3⟩ := csize3_simp p
  simp only [csize]; omega

end InitECandidate.Solver.Compiler.CrepToLoop
