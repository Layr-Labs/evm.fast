import Flapjack.Compiler.Backend.Semantics.WordSem.Props.EvaluateConsts

/-!
# RISC-V-weighted WordSem cost (`wordRvBudget`)

Split out from `WordCost.lean` so `Compiler.WordToStack.Basic` can import `wordRvBudget`
without a circular dependency (`WordCost.lean` imports `Compiler.WordToStack.Basic` for
`wsize` and `CodeBoundedW`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.WordSemStateFiniteExact

section
variable {width : Nat} [NeZero width] {C F : Type}

/-- Weighted RISC-V step budget along `WordSemStateFiniteExact.evaluate p s`. -/
noncomputable def wordRvBudget (Sc Sl Sr : Nat)
    (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) : Nat :=
  match p with
  | .mustTerminate q =>
      if _h : s.termdep = 0 then 0
      else wordRvBudget Sc Sl Sr q
        { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 }
  | .seq c1 c2 =>
      match _h : fixClock s (evaluate c1 s) with
      | (none, s1) => wordRvBudget Sc Sl Sr c1 s + wordRvBudget Sc Sl Sr c2 s1
      | (some _, _) => wordRvBudget Sc Sl Sr c1 s
  | .ite cmp r1 ri c1 c2 =>
      match getVar r1 s, getVarImm ri s with
      | some x, some y =>
          match wordSemWordCmp cmp x y with
          | some true => wordRvBudget Sc Sl Sr c1 s
          | some false => wordRvBudget Sc Sl Sr c2 s
          | none => 0
      | _, _ => 0
  | .loop names c exitNames =>
      match _hs : cutState (names, .ln) s with
      | none => 0
      | some s' =>
          match _h : fixClock s' (evaluate c s') with
          | (res, s1) =>
              if wordSemContLoop res then
                if _hc : s1.clock = 0 then wordRvBudget Sc Sl Sr c s'
                else wordRvBudget Sc Sl Sr c s' + (Sl + 2) +
                  wordRvBudget Sc Sl Sr (wordSemSTOP (.loop names c exitNames)) (decClock s1)
              else wordRvBudget Sc Sl Sr c s'
  | .raise _ => Sr
  | .shareInst _ _ _ => 1
  | .call ret dest args handler =>
      match (generalizing := false) getVars args s with
      | none => 0
      | some xs =>
          if wordSemBadDestArgs dest args then 0
          else
            match (generalizing := false) wordSemFindCode dest (wordSemAddRetLoc ret xs)
                s.code s.stackSize with
            | none => 0
            | some (args1, prog, ss) =>
                match (generalizing := false) ret with
                | none =>
                    match (generalizing := false) handler with
                    | none =>
                        if _hc : s.clock = 0 then 0
                        else Sc + wordRvBudget Sc Sl Sr prog (callEnv args1 ss (decClock s))
                    | some _ => 0
                | some (n, names, retHandler, l1, l2) =>
                    if sptDomainEmpty names.1 ∨ ¬ n.Nodup then 0
                    else
                      match (generalizing := false) wordSemCutEnvs names s.locals with
                      | none => 0
                      | some envs =>
                          if _hc : s.clock = 0 then 0
                          else
                            match _h : fixClock (callEnv args1 ss (pushEnv envs handler (decClock s)))
                                (evaluate prog (callEnv args1 ss (pushEnv envs handler (decClock s)))) with
                            | (some (.result x ys), s2) =>
                                if x ≠ .loc l1 l2 ∨ ys.length ≠ n.length then
                                  Sc + wordRvBudget Sc Sl Sr prog
                                    (callEnv args1 ss (pushEnv envs handler (decClock s)))
                                else
                                  match (generalizing := false) _hp : popEnv s2 with
                                  | none =>
                                      Sc + wordRvBudget Sc Sl Sr prog
                                        (callEnv args1 ss (pushEnv envs handler (decClock s)))
                                  | some s1 =>
                                      if sptDomainEqUnion s1.locals envs.1 envs.2 then
                                        Sc + wordRvBudget Sc Sl Sr prog
                                          (callEnv args1 ss (pushEnv envs handler (decClock s))) +
                                          wordRvBudget Sc Sl Sr retHandler (setVars n ys s1)
                                      else
                                        Sc + wordRvBudget Sc Sl Sr prog
                                          (callEnv args1 ss (pushEnv envs handler (decClock s)))
                            | (some (.exception x y), s2) =>
                                match (generalizing := false) handler with
                                | none =>
                                    Sc + wordRvBudget Sc Sl Sr prog
                                      (callEnv args1 ss (pushEnv envs handler (decClock s)))
                                | some (hn, hprog, hl1, hl2) =>
                                    if x ≠ .loc hl1 hl2 then
                                      Sc + wordRvBudget Sc Sl Sr prog
                                        (callEnv args1 ss (pushEnv envs handler (decClock s)))
                                    else if sptDomainEqUnion s2.locals envs.1 envs.2 then
                                      Sc + wordRvBudget Sc Sl Sr prog
                                        (callEnv args1 ss (pushEnv envs handler (decClock s))) +
                                        wordRvBudget Sc Sl Sr hprog (setVar hn y s2)
                                    else
                                      Sc + wordRvBudget Sc Sl Sr prog
                                        (callEnv args1 ss (pushEnv envs handler (decClock s)))
                            | (_, _) =>
                                Sc + wordRvBudget Sc Sl Sr prog
                                  (callEnv args1 ss (pushEnv envs handler (decClock s)))
  | _ => 0
termination_by (s.termdep, s.clock, sizeOf p)
decreasing_by
  all_goals
    simp_wf
    apply wordSemLex
    try (have hfc := fixClock_IMP_LESS_EQ _ _ _ _ _h)
    try (have hcs := cutState_clock_termdep _ _ _ _hs)
    try (have hpc := popEnv_clock _ _ _hp)
    try (have hpt := popEnv_termdep _ _ _hp)
    try simp only [WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.decClock,
      WordSemStateFiniteExact.setVars, WordSemStateFiniteExact.setVar,
      WordSemStateFiniteExact.pushEnv_clock, WordSemStateFiniteExact.pushEnv_termdep,
      wordSemSTOP, true_and] at *
    omega

end

end InitECandidate.Solver.RvBound
