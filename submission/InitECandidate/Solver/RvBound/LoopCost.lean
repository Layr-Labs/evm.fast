import Flapjack.Pancake.Semantics.LoopSemStateExact.Evaluate
import Flapjack.Pancake.Semantics.LoopProps.EvaluateClockExact
import Flapjack.Pancake.Proofs.LoopLive.Optimise

/-!
# RISC-V-weighted LoopSem cost (`loopRvBudget`)

Exact counterpart of `wordRvBudget` at the `LoopSemStateFiniteExact` level:
* `.call` contributes `Sc` (when it enters the callee);
* `.loop` back-edge contributes `Sl + 2` (when `s2.clock ≠ 0`);
* `.raise` contributes `Sr`;
* `.shMem` contributes `1`;
* `.tick`, `.ite`, `.mark`, `.seq`, and all other leaves contribute `0`.

Also proves clock-addition invariance (`loopRvBudget_addClock`) and invariance under
`LoopLive`/`LoopCall` (`loopRvBudget_optimise`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.LoopSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Basis.Pure.MlString

section
variable {width : Nat} [NeZero width] {F : Type}

/-- Weighted RISC-V step budget along `LoopSemStateFiniteExact.evaluate p s`. -/
def loopRvBudget (Sc Sl Sr : Nat) :
    HolLoopProg width → LoopSemStateFiniteExact width F → Nat
  | .seq c1 c2, s =>
      match _h : fixClock s (evaluate c1 s) with
      | (none, s1) => loopRvBudget Sc Sl Sr c1 s + loopRvBudget Sc Sl Sr c2 s1
      | (some _, _) => loopRvBudget Sc Sl Sr c1 s
  | .ite cmp r1 ri c1 c2 _, s =>
      match sptLookup r1 s.locals, getVarImm ri s with
      | some (.word x), some (.word y) =>
          if wordCmpHOL cmp x y then loopRvBudget Sc Sl Sr c1 s
          else loopRvBudget Sc Sl Sr c2 s
      | _, _ => 0
  | .mark p, s => loopRvBudget Sc Sl Sr p s
  | .loop liveIn body liveOut, s =>
      match _hc : cutRes liveIn (none, s) with
      | (none, s1) =>
          match _hb : fixClock s1 (evaluate body s1) with
          | (none, s2) =>
              if s2.clock = 0 then loopRvBudget Sc Sl Sr body s1
              else loopRvBudget Sc Sl Sr body s1 + (Sl + 2) +
                loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2
          | (some (.continue 0), s2) =>
              if s2.clock = 0 then loopRvBudget Sc Sl Sr body s1
              else loopRvBudget Sc Sl Sr body s1 + (Sl + 2) +
                loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2
          | (_, _) => loopRvBudget Sc Sl Sr body s1
      | _ => 0
  | .raise _, _ => Sr
  | .shMem _ _ _, _ => 1
  | .call ret dest argvars handler, s =>
      match getVars argvars s with
      | none => 0
      | some argvals =>
          match findCode dest argvals s.code with
          | none => 0
          | some (env, prog) =>
              match ret with
              | none =>
                  if handler.isSome then 0
                  else if _hz : s.clock = 0 then 0
                  else Sc + loopRvBudget Sc Sl Sr prog { decClock s with locals := env }
              | some (ns, live) =>
                  if ¬ ns.Nodup then 0
                  else match _hc : cutRes live (none, s) with
                  | (none, s1) =>
                      match _hf : fixClock { s1 with locals := env }
                          (evaluate prog { s1 with locals := env }) with
                      | (some (.result retvs), st) =>
                          if retvs.length ≠ ns.length then
                            Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          else match handler with
                          | none => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          | some (_, _, r, _) =>
                              Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env } +
                                loopRvBudget Sc Sl Sr r (setVars ns retvs { st with locals := s1.locals })
                      | (some (.exception exn), st) =>
                          match handler with
                          | none => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          | some (n, h, _, _) =>
                              Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env } +
                                loopRvBudget Sc Sl Sr h (setVar n exn { st with locals := s1.locals })
                      | (_, _) => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                  | _ => 0
  | _, _ => 0
termination_by prog s => (s.clock, sizeOf prog)
decreasing_by
  · exact Prod.Lex.right _ (by simp; omega)
  · have h1 := fixClock_eq_clock_le _h
    rcases Nat.lt_or_eq_of_le h1 with hlt | heq
    · exact Prod.Lex.left _ _ hlt
    · exact heq ▸ Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · have h1 := cutRes_none_clock _hc; have h2 := fixClock_eq_clock_le _hb
    exact Prod.Lex.left _ _ (by omega)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · have h1 := cutRes_none_clock _hc; have h2 := fixClock_eq_clock_le _hb
    exact Prod.Lex.left _ _ (by omega)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (by simp [decClock]; omega)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · have h1 := cutRes_none_clock _hc; have h2 := fixClock_eq_clock_le _hf
    simp only [setVars] at *; exact Prod.Lex.left _ _ (by omega)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)
  · have h1 := cutRes_none_clock _hc; have h2 := fixClock_eq_clock_le _hf
    simp only [setVar] at *; exact Prod.Lex.left _ _ (by omega)
  · exact Prod.Lex.left _ _ (cutRes_none_clock _hc)

variable (Sc Sl Sr : Nat)

@[simp] theorem loopRvBudget_skip (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr .skip s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_fail (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr .fail s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_assign (v : Nat) (e : HolLoopExp width)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.assign v e) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_primitive (lhss : List Nat) (pop : PrimOp) (rhss : List Nat)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.primitive lhss pop rhss) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_arith (a : LoopArith) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.arith a) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_store (e : HolLoopExp width) (v : Nat)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.store e v) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_setGlobal (dst : BitVec 5) (e : HolLoopExp width)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.setGlobal dst e) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_load32 (a v : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.load32 a v) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_loadByte (a v : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.loadByte a v) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_store32 (a w : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.store32 a w) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_storeByte (a w : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.storeByte a w) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_break (k : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.break k) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_continue (k : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.continue k) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_raise (n : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.raise n) s = Sr := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_return (ns : List Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.return ns) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_shMem (op : WordMemOp) (v : Nat) (ad : HolLoopExp width)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.shMem op v ad) s = 1 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_tick (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr .tick s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_locValue (r l1 : Nat) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.locValue r l1) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_ffi (idx : MlString) (a b c d : Nat) (cs : NumSet)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.ffi idx a b c d cs) s = 0 := by simp [loopRvBudget]

@[simp] theorem loopRvBudget_mark (p : HolLoopProg width) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.mark p) s = loopRvBudget Sc Sl Sr p s := by simp [loopRvBudget]

theorem loopRvBudget_seq_eq (c1 c2 : HolLoopProg width) (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.seq c1 c2) s =
      match evaluate c1 s with
      | (none, s1) => loopRvBudget Sc Sl Sr c1 s + loopRvBudget Sc Sl Sr c2 s1
      | (some _, _) => loopRvBudget Sc Sl Sr c1 s := by
  rw [loopRvBudget]
  have hf := fix_clock_evaluate c1 s
  rcases h : evaluate c1 s with ⟨r1, s1⟩
  rw [h] at hf
  split
  · rename_i s1' hm; rw [hf] at hm; cases hm; rfl
  · rename_i v s1' hm; rw [hf] at hm; cases hm; rfl

theorem loopRvBudget_loop_eq (liveIn : NumSet) (body : HolLoopProg width) (liveOut : NumSet)
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s =
      match cutRes liveIn (none, s) with
      | (none, s1) =>
          match evaluate body s1 with
          | (none, s2) =>
              if s2.clock = 0 then loopRvBudget Sc Sl Sr body s1
              else loopRvBudget Sc Sl Sr body s1 + (Sl + 2) +
                loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2
          | (some (.continue 0), s2) =>
              if s2.clock = 0 then loopRvBudget Sc Sl Sr body s1
              else loopRvBudget Sc Sl Sr body s1 + (Sl + 2) +
                loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2
          | (_, _) => loopRvBudget Sc Sl Sr body s1
      | _ => 0 := by
  rw [loopRvBudget.eq_def]
  simp only
  split
  · rename_i s1 hm1; rw [hm1]; simp only
    split
    · rename_i s2 hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]
    · rename_i s2 hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]; rfl
    · rename_i rb s2 hne1 hne2 hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]
      cases rb with
      | none => exact absurd rfl hne1
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero => exact absurd rfl hne2
          | succ _ => rfl
        | _ => rfl
  · rename_i x hne
    rcases hc : cutRes liveIn (none, s) with ⟨rx, sx⟩
    cases rx with
    | none => exact absurd hc (hne sx)
    | some _ => rfl

theorem loopRvBudget_call_eq (ret : Option (List Nat × NumSet)) (dest : Option Nat)
    (argvars : List Nat)
    (handler : Option (Nat × HolLoopProg width × HolLoopProg width × NumSet))
    (s : LoopSemStateFiniteExact width F) :
    loopRvBudget Sc Sl Sr (.call ret dest argvars handler) s =
      match getVars argvars s with
      | none => 0
      | some argvals =>
          match findCode dest argvals s.code with
          | none => 0
          | some (env, prog) =>
              match ret with
              | none =>
                  if handler.isSome then 0
                  else if s.clock = 0 then 0
                  else Sc + loopRvBudget Sc Sl Sr prog { decClock s with locals := env }
              | some (ns, live) =>
                  if ¬ ns.Nodup then 0
                  else match cutRes live (none, s) with
                  | (none, s1) =>
                      match evaluate prog { s1 with locals := env } with
                      | (some (.result retvs), st) =>
                          if retvs.length ≠ ns.length then
                            Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          else match handler with
                          | none => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          | some (_, _, r, _) =>
                              Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env } +
                                loopRvBudget Sc Sl Sr r (setVars ns retvs { st with locals := s1.locals })
                      | (some (.exception exn), st) =>
                          match handler with
                          | none => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                          | some (n, h, _, _) =>
                              Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env } +
                                loopRvBudget Sc Sl Sr h (setVar n exn { st with locals := s1.locals })
                      | (_, _) => Sc + loopRvBudget Sc Sl Sr prog { s1 with locals := env }
                  | _ => 0 := by
  rw [loopRvBudget.eq_def]
  simp only
  cases getVars argvars s; · rfl
  rename_i argvals; simp only
  cases findCode dest argvals s.code; · rfl
  rename_i ep; rcases ep with ⟨env, prog⟩; simp only
  cases ret; · rfl
  rename_i rl; rcases rl with ⟨ns, live⟩; simp only
  by_cases hnd : ¬ ns.Nodup
  · simp [hnd]
  simp only [hnd, ↓reduceIte]
  split
  · rename_i s1 hm1; rw [hm1]; simp only
    split
    · rename_i retvs st hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]
    · rename_i exn st hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]
    · rename_i rp st hne1 hne2 hm2; rw [fix_clock_evaluate] at hm2; rw [hm2]
      cases rp with
      | none => rfl
      | some v =>
        cases v with
        | result retvs => exact absurd rfl (hne1 retvs)
        | exception exn => exact absurd rfl (hne2 exn)
        | _ => rfl
  · rename_i x hne
    rcases hc : cutRes live (none, s) with ⟨rx, sx⟩
    cases rx with
    | none => exact absurd hc (hne sx)
    | some _ => rfl

/-- A Loop program containing no `.loop`, `.call`, `.raise`, or `.shMem` always has
`loopRvBudget = 0`. -/
def loopZeroBudget : HolLoopProg width → Bool
  | .seq a b => loopZeroBudget a && loopZeroBudget b
  | .ite _ _ _ a b _ => loopZeroBudget a && loopZeroBudget b
  | .mark p => loopZeroBudget p
  | .loop _ _ _ => false
  | .call _ _ _ _ => false
  | .raise _ => false
  | .shMem _ _ _ => false
  | _ => true

theorem loopRvBudget_eq_zero_of_zeroBudget :
    ∀ (p : HolLoopProg width) (s : LoopSemStateFiniteExact width F),
      loopZeroBudget p = true → loopRvBudget Sc Sl Sr p s = 0
  | .seq a b, s, h => by
      simp only [loopZeroBudget, Bool.and_eq_true] at h
      rw [loopRvBudget_seq_eq]
      rcases evaluate a s with ⟨r, s1⟩
      cases r
      · simp [loopRvBudget_eq_zero_of_zeroBudget a s h.1, loopRvBudget_eq_zero_of_zeroBudget b s1 h.2]
      · exact loopRvBudget_eq_zero_of_zeroBudget a s h.1
  | .ite cmp r1 ri a b live, s, h => by
      simp only [loopZeroBudget, Bool.and_eq_true] at h
      rw [loopRvBudget.eq_def]; simp only
      cases sptLookup r1 s.locals with
      | none => rfl
      | some x =>
        cases getVarImm ri s with
        | none => simp
        | some y =>
          cases x with
          | loc _ _ => simp
          | word wx =>
            cases y with
            | loc _ _ => simp
            | word wy =>
              by_cases hc : wordCmpHOL cmp wx wy = true
              · simp [hc, loopRvBudget_eq_zero_of_zeroBudget a s h.1]
              · simp [hc, loopRvBudget_eq_zero_of_zeroBudget b s h.2]
  | .mark p, s, h => by
      simp only [loopZeroBudget] at h
      rw [loopRvBudget_mark]; exact loopRvBudget_eq_zero_of_zeroBudget p s h
  | .loop _ _ _, _, h => by simp [loopZeroBudget] at h
  | .call _ _ _ _, _, h => by simp [loopZeroBudget] at h
  | .raise _, _, h => by simp [loopZeroBudget] at h
  | .shMem _ _ _, _, h => by simp [loopZeroBudget] at h
  | .skip, _, _ | .fail, _, _ | .assign _ _, _, _ | .primitive _ _ _, _, _ | .arith _, _, _
  | .store _ _, _, _ | .setGlobal _ _, _, _ | .load32 _ _, _, _ | .loadByte _ _, _, _
  | .store32 _ _, _, _ | .storeByte _ _, _, _ | .break _, _, _ | .continue _, _, _
  | .return _, _, _ | .tick, _, _ | .locValue _ _, _, _ | .ffi _ _ _ _ _ _, _, _ => by
      simp [loopRvBudget]

theorem loopZeroBudget_nestedSeq : ∀ ps : List (HolLoopProg width),
    loopZeroBudget (loopNestedSeqHOL ps) = ps.all loopZeroBudget
  | [] => by simp [loopNestedSeqHOL, loopZeroBudget]
  | p :: ps => by simp [loopNestedSeqHOL, loopZeroBudget, loopZeroBudget_nestedSeq ps]

/-- Adding clock to a non-timeout, non-error Loop evaluation leaves `loopRvBudget` unchanged. -/
theorem loopRvBudget_addClock (p : HolLoopProg width) (s : LoopSemStateFiniteExact width F)
    (r : Option (LoopResultExact width)) (s' : LoopSemStateFiniteExact width F) (k : Nat)
    (hev : evaluate p s = (r, s')) (hnt : r ≠ some .timeOut) (hne : r ≠ some .error) :
    loopRvBudget Sc Sl Sr p { s with clock := s.clock + k } = loopRvBudget Sc Sl Sr p s := by
  induction hcl : (s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing p s r s' with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf p) →
      evaluate q u = (rq, uq) → rq ≠ some .timeOut → rq ≠ some .error →
      loopRvBudget Sc Sl Sr q { u with clock := u.clock + k } = loopRvBudget Sc Sl Sr q u :=
    fun q u rq uq hlt h1 h2 h3 => ih _ hlt q u rq uq h1 h2 h3 rfl
  cases p with
  | seq c1 c2 =>
    rw [evaluate_seq] at hev
    rw [loopRvBudget_seq_eq, loopRvBudget_seq_eq]
    rcases he1 : evaluate c1 s with ⟨r1, s1⟩
    rw [he1] at hev
    have hr1nt : r1 ≠ some .timeOut := by
      rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
    have hadd1 := evaluate_add_clock_eq c1 s r1 s1 k he1 hr1nt
    rw [hadd1]
    have hb1 := ih' c1 s r1 s1 (Prod.Lex.right _ (by simp; omega)) he1 hr1nt hr1ne
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hc1 := evaluate_clock_snd c1 s; rw [he1] at hc1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1.clock, sizeOf c2) (s.clock, sizeOf (HolLoopProg.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hc1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      have hb2 := ih' c2 s1 r s' hlt2 hev hnt hne
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 live =>
    rw [evaluate] at hev
    rw [loopRvBudget, loopRvBudget]
    have hri : getVarImm ri { s with clock := s.clock + k } = getVarImm ri s := by
      cases ri <;> rfl
    rw [hri]
    cases hx : sptLookup r1 s.locals with
    | none => rfl
    | some xv =>
      cases xv with
      | loc _ _ => rfl
      | word x =>
        cases hy : getVarImm ri s with
        | none => rfl
        | some yv =>
          cases yv with
          | loc _ _ => rfl
          | word y =>
            simp only [hx, hy] at hev ⊢
            by_cases hc : wordCmpHOL cmp x y = true
            · simp only [hc, ↓reduceIte] at hev ⊢
              rcases h1 : evaluate c1 s with ⟨r1, s1⟩
              rw [h1] at hev
              have hr1nt : r1 ≠ some .timeOut := by
                rintro rfl; simp [cutRes] at hev; exact hnt hev.1.symm
              have hr1ne : r1 ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              exact ih' c1 s r1 s1 (Prod.Lex.right _ (by simp; omega)) h1 hr1nt hr1ne
            · simp only [hc, Bool.false_eq_true, ↓reduceIte] at hev ⊢
              rcases h2 : evaluate c2 s with ⟨r2, s2⟩
              rw [h2] at hev
              have hr2nt : r2 ≠ some .timeOut := by
                rintro rfl; simp [cutRes] at hev; exact hnt hev.1.symm
              have hr2ne : r2 ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              exact ih' c2 s r2 s2 (Prod.Lex.right _ (by simp; omega)) h2 hr2nt hr2ne
  | mark q =>
    rw [evaluate] at hev
    rw [loopRvBudget_mark, loopRvBudget_mark]
    exact ih' q s r s' (Prod.Lex.right _ (by simp)) hev hnt hne
  | loop liveIn body liveOut =>
    rw [evaluate] at hev
    rw [loopRvBudget_loop_eq, loopRvBudget_loop_eq]
    rcases hcut : cutRes liveIn (none, s) with ⟨rc, s1⟩
    rw [hcut] at hev
    have hcut_add : ∀ s1', cutRes liveIn (none, s) = (none, s1') →
        cutRes liveIn (none, { s with clock := s.clock + k }) =
          (none, { s1' with clock := s1'.clock + k }) := by
      intro s1' h
      exact cutRes_add_clock liveIn none s s1' none k h (by simp)
    cases rc with
    | some v =>
      by_cases hto : v = .timeOut
      · subst hto; simp only [Prod.mk.injEq] at hev; exact absurd hev.1.symm hnt
      · have hcut' := cutRes_add_clock liveIn none s s1 (some v) k hcut (by intro h; exact hto (Option.some.inj h))
        rw [hcut']
    | none =>
      simp only at hev
      rw [hcut_add s1 hcut]
      simp only
      have hs1clk := cutRes_none_clock hcut
      rcases hb : evaluate body s1 with ⟨rb, s2⟩
      have hfix1 : fixClock s1 (evaluate body s1) = (rb, s2) := by
        rw [fix_clock_evaluate, hb]
      rw [hfix1] at hev
      have hrbnt : rb ≠ some .timeOut := by
        rintro rfl; simp [LoopSemStateFiniteExact.exitLoop] at hev; exact hnt hev.1.symm
      have hrbne : rb ≠ some .error := by
        rintro rfl; simp [LoopSemStateFiniteExact.exitLoop] at hev; exact hne hev.1.symm
      have haddB := evaluate_add_clock_eq body s1 rb s2 k hb hrbnt
      rw [haddB]
      have hbudB := ih' body s1 rb s2 (Prod.Lex.left _ _ hs1clk) hb hrbnt hrbne
      have hs2clk : s2.clock < s.clock := by
        have := evaluate_clock_snd body s1; rw [hb] at this; dsimp only at this; omega
      cases rb with
      | none =>
        have hs2ne : s2.clock ≠ 0 := by
          intro h0
          simp only at hev
          rw [evaluate.eq_def] at hev
          unfold cutRes at hev; simp only at hev
          cases hcs2 : cutState liveIn s2 with
          | none => simp [hcs2] at hev; exact hne hev.1.symm
          | some cs2 =>
            have hclk2 := cutState_clock hcs2
            simp [hcs2, hclk2, h0] at hev
            exact hnt hev.1.symm
        have hs2ne' : s2.clock + k ≠ 0 := by omega
        simp only [hs2ne, hs2ne', ↓reduceIte]
        have hbudL := ih' (.loop liveIn body liveOut) s2 r s' (Prod.Lex.left _ _ hs2clk) hev hnt hne
        rw [hbudB, hbudL]
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero =>
            have hs2ne : s2.clock ≠ 0 := by
              intro h0
              simp only at hev
              rw [evaluate.eq_def] at hev
              unfold cutRes at hev; simp only at hev
              cases hcs2 : cutState liveIn s2 with
              | none => simp [hcs2] at hev; exact hne hev.1.symm
              | some cs2 =>
                have hclk2 := cutState_clock hcs2
                simp [hcs2, hclk2, h0] at hev
                exact hnt hev.1.symm
            have hs2ne' : s2.clock + k ≠ 0 := by omega
            simp only [hs2ne, hs2ne', ↓reduceIte]
            have hbudL := ih' (.loop liveIn body liveOut) s2 r s' (Prod.Lex.left _ _ hs2clk) hev hnt hne
            rw [hbudB, hbudL]
          | succ _ => exact hbudB
        | _ => exact hbudB
  | call ret dest argvars handler =>
    rw [evaluate] at hev
    rw [loopRvBudget_call_eq, loopRvBudget_call_eq]
    have hgvEq : getVars argvars { s with clock := s.clock + k } = getVars argvars s :=
      getVars_upd_clock s (s.clock + k) argvars
    rw [hgvEq]
    cases hgv : getVars argvars s with
    | none => rfl
    | some argvals =>
      simp only [hgv] at hev ⊢
      cases hfc : findCode dest argvals s.code with
      | none => rfl
      | some ep =>
        rcases ep with ⟨env, prog⟩
        simp only [hfc] at hev ⊢
        cases ret with
        | none =>
          by_cases hh : handler.isSome = true
          · simp [hh]
          simp only [hh, Bool.false_eq_true, ↓reduceIte] at hev ⊢
          by_cases hz : s.clock = 0
          · simp [hz] at hev; exact absurd hev.1.symm hnt
          have hz' : ¬ s.clock + k = 0 := by omega
          simp only [hz, hz', ↓reduceIte] at hev ⊢
          rcases hp : evaluate prog { decClock s with locals := env } with ⟨rp, sp⟩
          rw [hp] at hev
          have hrpnt : rp ≠ some .timeOut := by
            rintro rfl; simp at hev; exact hnt hev.1.symm
          have hrpne : rp ≠ some .error := by
            rintro rfl; simp at hev; exact hne hev.1.symm
          have hdec : ({ decClock { s with clock := s.clock + k } with locals := env } :
              LoopSemStateFiniteExact width F) =
              { { decClock s with locals := env } with clock := (decClock s).clock + k } := by
            simp only [decClock]; congr 1; omega
          rw [hdec]
          have hbud := ih' prog { decClock s with locals := env } rp sp
            (Prod.Lex.left _ _ (by simp [decClock]; omega)) hp hrpnt hrpne
          rw [hbud]
        | some rl =>
          rcases rl with ⟨ns, live⟩
          simp only at hev ⊢
          by_cases hnd : ¬ ns.Nodup
          · simp [hnd]
          simp only [hnd, ↓reduceIte] at hev ⊢
          rcases hcut : cutRes live (none, s) with ⟨rc, s1⟩
          rw [hcut] at hev
          cases rc with
          | some v =>
            by_cases hto : v = .timeOut
            · subst hto; simp only [Prod.mk.injEq] at hev; exact absurd hev.1.symm hnt
            · have hcut' := cutRes_add_clock live none s s1 (some v) k hcut (by intro h; exact hto (Option.some.inj h))
              rw [hcut']
          | none =>
            simp only at hev
            have hcut' := cutRes_add_clock live none s s1 none k hcut (by simp)
            rw [hcut']
            simp only
            have hs1clk := cutRes_none_clock hcut
            rcases hp : evaluate prog { s1 with locals := env } with ⟨rp, st⟩
            have hfix1 : fixClock { s1 with locals := env } (evaluate prog { s1 with locals := env }) = (rp, st) := by
              rw [fix_clock_evaluate, hp]
            rw [hfix1] at hev
            have hrpnt : rp ≠ some .timeOut := by
              rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
            have hrpne : rp ≠ some .error := by
              rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
            have haddP := evaluate_add_clock_eq prog { s1 with locals := env } rp st k hp hrpnt
            have hstEq : ({ { s1 with clock := s1.clock + k } with locals := env } :
                LoopSemStateFiniteExact width F) =
                { { s1 with locals := env } with clock := ({ s1 with locals := env } : LoopSemStateFiniteExact width F).clock + k } := rfl
            rw [hstEq, haddP]
            simp only
            have hbudP := ih' prog { s1 with locals := env } rp st
              (Prod.Lex.left _ _ hs1clk) hp hrpnt hrpne
            have hstclk : st.clock < s.clock := by
              have := evaluate_clock_snd prog { s1 with locals := env }; rw [hp] at this; dsimp only at this; omega
            cases rp with
            | none => exact congrArg (Sc + ·) hbudP
            | some v =>
              cases v with
              | result retvs =>
                simp only at hev ⊢
                by_cases hlen : retvs.length ≠ ns.length
                · simp [hlen, hbudP]
                simp only [hlen, ↓reduceIte] at hev ⊢
                cases handler with
                | none => simp [hbudP]
                | some hd =>
                  rcases hd with ⟨_, _, hr, lo⟩
                  simp only at hev ⊢
                  rcases hhr : evaluate hr (setVars ns retvs { st with locals := s1.locals }) with ⟨rr, sr⟩
                  rw [hhr] at hev
                  have hrrnt : rr ≠ some .timeOut := by
                    rintro rfl; simp [cutRes] at hev; exact hnt hev.1.symm
                  have hrrne : rr ≠ some .error := by
                    rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
                  have hbudR := ih' hr (setVars ns retvs { st with locals := s1.locals }) rr sr
                    (Prod.Lex.left _ _ (by simp [setVars]; exact hstclk)) hhr hrrnt hrrne
                  have hset : setVars ns retvs { st with clock := st.clock + k, locals := s1.locals } =
                      { setVars ns retvs { st with locals := s1.locals } with
                        clock := (setVars ns retvs { st with locals := s1.locals }).clock + k } := rfl
                  have hbudR' : loopRvBudget Sc Sl Sr hr (setVars ns retvs { st with clock := st.clock + k, locals := s1.locals }) =
                      loopRvBudget Sc Sl Sr hr (setVars ns retvs { st with locals := s1.locals }) := by
                    rw [hset]; exact hbudR
                  have hbudP' : loopRvBudget Sc Sl Sr prog { s1 with clock := s1.clock + k, locals := env } =
                      loopRvBudget Sc Sl Sr prog { s1 with locals := env } := hbudP
                  rw [hbudP', hbudR']
              | exception exn =>
                cases handler with
                | none => simp [hbudP]
                | some hd =>
                  rcases hd with ⟨hn, hh, _, lo⟩
                  simp only at hev ⊢
                  rcases hhh : evaluate hh (setVar hn exn { st with locals := s1.locals }) with ⟨rh, sh⟩
                  rw [hhh] at hev
                  have hrhnt : rh ≠ some .timeOut := by
                    rintro rfl; simp [cutRes] at hev; exact hnt hev.1.symm
                  have hrhne : rh ≠ some .error := by
                    rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
                  have hbudH := ih' hh (setVar hn exn { st with locals := s1.locals }) rh sh
                    (Prod.Lex.left _ _ (by simp [setVar]; exact hstclk)) hhh hrhnt hrhne
                  have hset : setVar hn exn { st with clock := st.clock + k, locals := s1.locals } =
                      { setVar hn exn { st with locals := s1.locals } with
                        clock := (setVar hn exn { st with locals := s1.locals }).clock + k } := rfl
                  have hbudH' : loopRvBudget Sc Sl Sr hh (setVar hn exn { st with clock := st.clock + k, locals := s1.locals }) =
                      loopRvBudget Sc Sl Sr hh (setVar hn exn { st with locals := s1.locals }) := by
                    rw [hset]; exact hbudH
                  have hbudP' : loopRvBudget Sc Sl Sr prog { s1 with clock := s1.clock + k, locals := env } =
                      loopRvBudget Sc Sl Sr prog { s1 with locals := env } := hbudP
                  rw [hbudP', hbudH']
              | _ => simp [hbudP]
  | _ => simp [loopRvBudget]

end

end InitECandidate.Solver.RvBound
