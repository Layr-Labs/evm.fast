import InitECandidate.Solver.RvBound.LabToTarget
import InitECandidate.Solver.Assembly.LabTarget
import Flapjack.Compiler.Backend.LabFilter.Proofs.FilterCorrect

/-!
# Weighted `LabFilter.filterSkip` and `machineLab_halt_rvBounded`

Every `.asm (.asmi (.inst .skip))` line deleted by `filterSkip` has `lineWeight = 0`.
Therefore, for any non-error, `noInstall` execution, `labRvCost` of the filtered LabSem run
is bounded by `labRvCost` of the unfiltered LabSem run (`filter_halt_rv`).

Composing domain alignment (`labRvCost_alignDM`, `labRvCost_alignSDM`), `filter_halt_rv`, and
`makeInit_riscv_labHalt_target_rvBounded` gives `machineLab_halt_rvBounded`:
a halting unfiltered LabSem run from `labst` at clock `K` is matched by a halting RISC-V run
within `labRvCost { labst with clock := K } + 1` steps.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Misc Flapjack.RiscV.L3 Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.LabLang
open Flapjack.Compiler.Backend.LabSem Flapjack.Compiler.Backend.LabProps
open Flapjack.Compiler.Backend.LabFilter Flapjack.Compiler.Backend.LabFilter.Proofs
open Flapjack.Compiler.Backend.LabToTarget Flapjack.Compiler.Backend.LabToTarget.FilterSkip
open Flapjack.Compiler.Backend.Semantics.TargetProps
open InitECandidate.Solver.Assembly (labFfis goodCodeFiltered' bufferNotFfi' noInstall_filterSkip)

/-- Stepping over `count` consecutive `.inst .skip` lines adds `0` to `labRvCost`. -/
theorem allSkips_labRvCost {C F : Type} :
    ∀ (count : Nat) (s : LabSem.State 64 C F),
      allSkips s.pc s.code count → s.failed = false →
      labRvCost { s with clock := s.clock + count } = labRvCost { s with pc := s.pc + count }
  | 0, s, _, _ => by simp
  | count + 1, s, hskips, hfail => by
    have h0 : ∃ bytes len, asmFetchAux s.pc s.code = some (.asm (.asmi (.inst .skip)) bytes len) := by
      simpa only [Nat.add_zero] using hskips.2 0 (by omega)
    obtain ⟨bytes, len, hfetch⟩ := h0
    have hrest : allSkips (s.pc + 1) s.code count := by
      refine ⟨?_, fun j hj => ?_⟩
      · rw [show s.pc + 1 + count = s.pc + (count + 1) by omega]; exact hskips.1
      · have := hskips.2 (j + 1) (by omega)
        rwa [show s.pc + (j + 1) = s.pc + 1 + j by omega] at this
    conv_lhs => rw [labRvCost]
    have hnz : s.clock + (count + 1) ≠ 0 := by omega
    simp only [hnz, ↓reduceIte, asmFetch, hfetch, asmInst, hfail, Bool.false_eq_true, asmWeight,
      Nat.zero_add]
    have hstep : incPc (decClock { s with clock := s.clock + (count + 1), failed := false }) =
        { { s with pc := s.pc + 1 } with clock := ({ s with pc := s.pc + 1 }).clock + count } := by
      simp only [incPc, decClock, ← hfail]; congr 1
    rw [hstep, allSkips_labRvCost count { s with pc := s.pc + 1 } hrest hfail]
    simp [Nat.add_assoc, Nat.add_comm 1 count, ← hfail]

theorem allSkips_labRvCost_clock {C F : Type} (count extra : Nat) (s : LabSem.State 64 C F)
    (hskips : allSkips s.pc s.code count) (hfail : s.failed = false) :
    labRvCost { s with clock := s.clock + extra + count } =
      labRvCost { s with pc := s.pc + count, clock := s.clock + extra } :=
  allSkips_labRvCost count { s with clock := s.clock + extra } hskips hfail

private theorem asmInstFilter {C F : Type} (instruction : HolInst 64)
    (sourceCompile : C → LabProgHOL 64 → Option (List (BitVec 8) × C))
    (pc : Nat) (t : LabSem.State 64 C F) :
    asmInst instruction { t with
      pc := pc, code := filterSkip t.code, compile := sourceCompile,
      compileOracle := fun n => ((t.compileOracle n).1, filterSkip (t.compileOracle n).2) } =
    { asmInst instruction t with
      pc := pc, code := filterSkip (asmInst instruction t).code, compile := sourceCompile,
      compileOracle := fun n => (((asmInst instruction t).compileOracle n).1,
        filterSkip ((asmInst instruction t).compileOracle n).2) } := by
  have hcode : (asmInst instruction t).code = t.code := (asmInstConsts instruction t).2.1
  rw [hcode]
  cases instruction with
  | skip => rfl
  | const => rfl
  | arith operation =>
    cases operation <;> simp only [asmInst, arithUpd, regImm]
    all_goals repeat' first | rfl | simp_all [binopUpd, updReg, assertState] | split
  | mem operator register address =>
    cases operator <;> simp only [asmInst, memOp, memLoad, memStore,
      memLoad32, memStore32, memLoadByte, memStoreByte, addrValue]
    all_goals repeat' first | rfl | simp_all [updReg, updMem, assertState] | split

private theorem asmInstRetime' {C F : Type} (instruction : HolInst 64) (pc clock : Nat)
    (t : LabSem.State 64 C F) :
    asmInst instruction { t with pc := pc, clock := clock } =
      { asmInst instruction t with pc := pc, clock := clock } := by
  cases instruction with
  | skip => rfl
  | const => rfl
  | arith operation =>
    cases operation <;> simp only [asmInst, arithUpd, regImm]
    all_goals repeat' first | rfl | simp_all [binopUpd, updReg, assertState] | split
  | mem operator register address =>
    cases operator <;> simp only [asmInst, memOp, memLoad, memStore,
      memLoad32, memStore32, memLoadByte, memStoreByte, addrValue]
    all_goals repeat' first | rfl | simp_all [updReg, updMem, assertState] | split

private theorem asmInstCompileEq {C F : Type} (instruction : HolInst 64) (t : LabSem.State 64 C F) :
    (asmInst instruction t).compile = t.compile ∧
      (asmInst instruction t).compileOracle = t.compileOracle := by
  cases instruction with
  | skip => exact ⟨rfl, rfl⟩
  | const => exact ⟨rfl, rfl⟩
  | arith operation =>
    cases operation <;> simp only [asmInst, arithUpd, regImm]
    all_goals repeat' first | rfl | simp_all [binopUpd, updReg, assertState] | split
  | mem operator register address =>
    cases operator <;> simp only [asmInst, memOp, memLoad, memStore,
      memLoad32, memStore32, memLoadByte, memStoreByte, addrValue]
    all_goals repeat' first | rfl | simp_all [updReg, updMem, assertState] | split

private theorem shareMemOp_code {C F : Type} (op : HolMemop) (reg : Nat) (ad : HolAddr 64)
    (s next : LabSem.State 64 C F) (res : HolFfiResult F)
    (h : shareMemOp op reg ad s = some (res, next)) :
    next.code = s.code := by
  unfold shareMemOp at h
  cases op <;> simp only [shareMemLoad, shareMemStore, addrValue, decClock, incPc, updReg] at h
  all_goals repeat' first | (split at h) | (simp only [Option.some.injEq, Prod.mk.injEq, reduceCtorEq] at h)
  all_goals try (obtain ⟨_, rfl⟩ := h; rfl)
  all_goals try (rcases h with ⟨_, rfl⟩; rfl)
  all_goals try cases h

private theorem getPcValueFilterEq {C F : Type} (lab : Lab)
    (s t : LabSem.State 64 C F) (hrel : LabFilter.Proofs.stateRel s t) :
    ∀ pc, getPcValue lab s = some pc →
      ∃ pc0, getPcValue lab t = some pc0 ∧ adjustPc pc0 t.code = pc := by
  rcases hrel with ⟨⟨_, rfl, _⟩, _⟩
  rcases lab with ⟨n1, n2⟩
  intro pc hpc
  exact locToPcEqSome n1 n2 t.code pc hpc

set_option maxHeartbeats 600000 in
/-- Weighted `filterCorrect` for `noInstall` code: the filtered execution's `labRvCost` is
at most the unfiltered execution's `labRvCost` at `s1.clock + extra`. -/
theorem filterCorrectW {C F : Type}
    (s1 t1 : LabSem.State 64 C F) (res : MachineResult) (s2 : LabSem.State 64 C F)
    (heval : evaluate s1 = (res, s2)) (hne : res ≠ .error)
    (hrel : LabFilter.Proofs.stateRel s1 t1) (hni : noInstall t1.code) :
    ∃ extra t2, evaluate { t1 with clock := s1.clock + extra } = (res, t2) ∧
      s2.ffi = t2.ffi ∧
      labRvCost s1 ≤ labRvCost { t1 with clock := s1.clock + extra } := by
  suffices main : ∀ clock (s1 t1 : LabSem.State 64 C F) (res : MachineResult) (s2 : LabSem.State 64 C F),
      s1.clock = clock → evaluate s1 = (res, s2) → res ≠ .error →
      LabFilter.Proofs.stateRel s1 t1 → noInstall t1.code →
      ∃ extra t2, evaluate { t1 with clock := s1.clock + extra } = (res, t2) ∧
        s2.ffi = t2.ffi ∧
        labRvCost s1 ≤ labRvCost { t1 with clock := s1.clock + extra } by
    exact main s1.clock s1 t1 res s2 rfl heval hne hrel hni
  intro clock
  induction clock using Nat.strong_induction_on with
  | h clock ih =>
  intro s1 t1 res s2 hclock heval hne hrel hni
  have hfailed : t1.failed = false := hrel.2
  by_cases hc : s1.clock = 0
  · rw [evaluate, if_pos hc] at heval
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj heval
    refine ⟨0, { t1 with clock := 0 }, ?_, ?_, by rw [labRvCost_clock_zero _ hc]; exact Nat.zero_le _⟩
    · simp [hc, evaluate]
    · rcases hrel with ⟨⟨_, rfl, _⟩, _⟩; rfl
  have hsclock : s1.clock = t1.clock := by rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs]
  have htclock : t1.clock ≠ 0 := by omega
  cases hf : asmFetch s1 with
  | none =>
    rw [evaluate, if_neg hc, hf] at heval
    exact absurd (Prod.mk.inj heval).1.symm hne
  | some line =>
    have hf_adj : asmFetchAux (adjustPc t1.pc t1.code) (filterSkip t1.code) = some line := by
      rcases hrel with ⟨⟨_, hs, _⟩, _⟩; simpa only [hs, asmFetch] using hf
    obtain ⟨count, halign, hskips⟩ := asmFetchAuxEq2 t1.pc t1.code (some line) hf_adj
    cases line with
    | label _ _ _ =>
      rw [evaluate, if_neg hc, hf] at heval
      exact absurd (Prod.mk.inj heval).1.symm hne
    | asm a bytes len =>
      cases a with
      | asmi ins =>
        cases ins with
        | inst instruction =>
          rw [evaluate, if_neg hc, hf] at heval
          by_cases hfail : (asmInst instruction s1).failed = true
          · simp only [hfail, ↓reduceIte] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
          · have hok : (asmInst instruction s1).failed = false := Bool.eq_false_iff.mpr hfail
            simp only [hok, Bool.false_eq_true, ↓reduceIte] at heval
            rcases hrel with ⟨⟨sourceCompile, hs_eq, hcompile⟩, _⟩
            have hinst_eq : asmInst instruction s1 =
                { asmInst instruction t1 with
                  pc := adjustPc t1.pc t1.code, code := filterSkip t1.code,
                  compile := sourceCompile,
                  compileOracle := fun n => ((t1.compileOracle n).1, filterSkip (t1.compileOracle n).2) } := by
              rw [hs_eq]
              have h1 := asmInstFilter instruction sourceCompile (adjustPc t1.pc t1.code) t1
              have h2 := (asmInstConsts instruction t1).2.1
              have h3 := (asmInstCompileEq instruction t1).2
              simpa only [h2, h3] using h1
            have htok : (asmInst instruction t1).failed = false := by
              have := congrArg LabSem.State.failed hinst_eq; simpa [hok] using this.symm
            have hcode_i := (asmInstConsts instruction t1).2.1
            have hclk_i := (asmInstConsts instruction t1).2.2.1
            have hmeta_i := asmInstCompileEq instruction t1
            have hadj := adjustPcAllSkips count t1.pc t1.code hskips
            let s1' := incPc (decClock (asmInst instruction s1))
            let t1' := incPc (decClock (asmInst instruction { t1 with pc := t1.pc + count }))
            have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
              refine ⟨⟨sourceCompile, ?_, ?_⟩, ?_⟩
              · simp only [s1', t1', hinst_eq, asmInstRetime', incPc, decClock, hcode_i, hclk_i, ← hadj]
                congr 1
                funext n; rw [hmeta_i.2]
              · simp only [t1', asmInstRetime', incPc, decClock, hmeta_i.1]; exact hcompile
              · simp only [t1', asmInstRetime', incPc, decClock]; exact htok
            have hs1'clk : s1'.clock < clock := by
              simp only [s1', incPc, decClock, (asmInstConsts instruction s1).2.2.1]; omega
            have hni' : noInstall t1'.code := by
              simpa only [t1', asmInstRetime', incPc, decClock, hcode_i] using hni
            obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
              ih s1'.clock hs1'clk s1' t1' res s2 rfl heval hne hrel' hni'
            have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
            simp only [Nat.add_zero] at hskipEv
            have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
            have hnz : t1.clock + extra ≠ 0 := by omega
            have hstep : incPc (decClock (asmInst instruction { t1 with pc := t1.pc + count, clock := t1.clock + extra })) =
                { t1' with clock := s1'.clock + extra } := by
              simp only [t1', s1', asmInstRetime', incPc, decClock,
                (asmInstConsts instruction s1).2.2.1, hsclock]
              congr 1; omega
            refine ⟨extra + count, t2, ?_, hffi, ?_⟩
            · rw [hsclock, ← Nat.add_assoc, hskipEv]
              rw [evaluate, if_neg hnz]; simp only [asmFetch, halign, asmInstRetime', htok, Bool.false_eq_true, ↓reduceIte]
              have hstep' : incPc (decClock { asmInst instruction t1 with pc := t1.pc + count, clock := t1.clock + extra, failed := false }) =
                  { t1' with clock := s1'.clock + extra } := by
                rw [← htok, ← asmInstRetime']; exact hstep
              rw [hstep']; exact hrun
            · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hok, Bool.false_eq_true, ↓reduceIte]
              rw [hsclock, ← Nat.add_assoc, hskipCost]
              conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, asmInstRetime', htok, Bool.false_eq_true, ↓reduceIte]
              have hstep' : incPc (decClock { asmInst instruction t1 with pc := t1.pc + count, clock := t1.clock + extra, failed := false }) =
                  { t1' with clock := s1'.clock + extra } := by
                rw [← htok, ← asmInstRetime']; exact hstep
              rw [hstep']
              change asmWeight (.inst instruction) + labRvCost s1' ≤
                asmWeight (.inst instruction) + labRvCost { t1' with clock := s1'.clock + extra }
              omega
        | jumpReg reg =>
          rw [evaluate, if_neg hc, hf] at heval
          cases hr : s1.regs reg with
          | word _ => simp only [hr] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
          | loc sid lid =>
            simp only [hr] at heval
            cases hpc : locToPc sid lid s1.code with
            | none => simp only [hpc] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
            | some pc =>
              simp only [hpc] at heval
              have htr : t1.regs reg = .loc sid lid := by rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs] at hr; exact hr
              have ⟨pc0, hpc0, hadj⟩ : ∃ pc0, locToPc sid lid t1.code = some pc0 ∧ adjustPc pc0 t1.code = pc := by
                rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs] at hpc
                exact locToPcEqSome sid lid t1.code pc hpc
              let s1' := updPc pc (decClock s1)
              let t1' := updPc pc0 (decClock t1)
              have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
                rcases hrel with ⟨⟨sc, rfl, hcomp⟩, hf0⟩
                exact ⟨⟨sc, by simp [s1', t1', updPc, decClock, hadj], hcomp⟩, hf0⟩
              obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
                ih s1'.clock (by simp [s1', updPc, decClock]; omega) s1' t1' res s2 rfl heval hne hrel' hni
              have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
              simp only [Nat.add_zero] at hskipEv
              have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
              have hnz : t1.clock + extra ≠ 0 := by omega
              have hst : updPc pc0 (decClock { t1 with pc := t1.pc + count, clock := t1.clock + extra }) =
                  { t1' with clock := s1'.clock + extra } := by
                simp only [t1', s1', updPc, decClock, hsclock]; congr 1; omega
              refine ⟨extra + count, t2, ?_, hffi, ?_⟩
              · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
                simp only [asmFetch, halign, htr, hpc0, hst]; exact hrun
              · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hr, hpc]
                rw [hsclock, ← Nat.add_assoc, hskipCost]
                conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, htr, hpc0, hst]
                dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
        | _ =>
          rw [evaluate, if_neg hc, hf] at heval
          exact absurd (Prod.mk.inj heval).1.symm hne
      | cbw r1 r2 =>
        rw [evaluate, if_neg hc, hf] at heval
        cases hr1 : s1.regs r1 with
        | loc _ _ => simp only [hr1] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word w1 =>
        cases hr2 : s1.regs r2 with
        | loc _ _ => simp only [hr1, hr2] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word w2 =>
        simp only [hr1, hr2] at heval
        cases hbw : wordSemBufferWrite s1.codeBuffer w1 (w2.setWidth 8) with
        | none => simp only [hbw] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some buf =>
          simp only [hbw] at heval
          rcases hrel with ⟨⟨sc, hs_eq, hcomp⟩, _⟩
          have htr1 : t1.regs r1 = .word w1 := by rw [hs_eq] at hr1; exact hr1
          have htr2 : t1.regs r2 = .word w2 := by rw [hs_eq] at hr2; exact hr2
          have htbw : wordSemBufferWrite t1.codeBuffer w1 (w2.setWidth 8) = some buf := by
            rw [hs_eq] at hbw; exact hbw
          have hadj := adjustPcAllSkips count t1.pc t1.code hskips
          let s1' := incPc (decClock { s1 with codeBuffer := buf })
          let t1' := incPc (decClock { t1 with pc := t1.pc + count, codeBuffer := buf })
          have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
            refine ⟨⟨sc, ?_, hcomp⟩, hfailed⟩
            simp only [s1', t1', hs_eq, incPc, decClock, ← hadj]
          obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
            ih s1'.clock (by simp [s1', incPc, decClock]; omega) s1' t1' res s2 rfl heval hne hrel' hni
          have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hskipEv
          have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
          have hnz : t1.clock + extra ≠ 0 := by omega
          have hst : incPc (decClock { { t1 with pc := t1.pc + count, clock := t1.clock + extra } with codeBuffer := buf }) =
              { t1' with clock := s1'.clock + extra } := by
            simp only [t1', s1', incPc, decClock, hsclock]; congr 1; omega
          refine ⟨extra + count, t2, ?_, hffi, ?_⟩
          · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
            simp only [asmFetch, halign, htr1, htr2, htbw, hst]; exact hrun
          · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hr1, hr2, hbw]
            rw [hsclock, ← Nat.add_assoc, hskipCost]
            conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, htr1, htr2, htbw, hst]
            dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
      | shareMem op reg ad =>
        rw [evaluate, if_neg hc, hf] at heval; dsimp only at heval
        rcases hrel with ⟨⟨sc, hs_eq, hcomp⟩, _⟩
        split at heval
        · exact absurd (Prod.mk.inj heval).1.symm hne
        · rename_i o next hp
          obtain ⟨rfl, rfl⟩ := Prod.mk.inj heval
          obtain ⟨targetNext, htarget, hffi⟩ := shareMemOpFfiFinalFilterCorrect t1 count op reg ad sc o next
            ⟨hskips, htclock, hcomp, hfailed, by simpa only [hs_eq] using hp⟩
          have hlookup : shareMemOp op reg ad { t1 with pc := t1.pc + count } = some (.final o, targetNext) := by
            simpa only [Nat.add_comm count t1.pc] using htarget
          have hrun := allSkipsEvaluate count t1 ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hrun
          have hsc := allSkips_labRvCost count t1 hskips hfailed
          refine ⟨count, targetNext, ?_, hffi, ?_⟩
          · rw [hsclock, hrun, evaluate, if_neg htclock]; simp only [asmFetch, halign]
            split <;> simp_all
          · conv_lhs => rw [labRvCost, if_neg hc, hf]; dsimp only
            rw [hsclock, hsc]
            conv_rhs => rw [labRvCost, if_neg htclock]; simp only [asmFetch, halign]
            split <;> split <;> simp_all
        · rename_i ffi retB next hp
          obtain ⟨targetNext, htarget⟩ := shareMemOpFfiReturnFilterCorrect t1 count op reg ad sc ffi retB next
            ⟨hskips, htclock, hcomp, hfailed, by simpa only [hs_eq] using hp⟩
          let s1' := { next with ioRegs := holShiftSeq 1 next.ioRegs, ioFpRegs := holShiftSeq 1 next.ioFpRegs }
          let t1' := { targetNext with ioRegs := holShiftSeq 1 targetNext.ioRegs, ioFpRegs := holShiftSeq 1 targetNext.ioFpRegs }
          have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
            rcases (htarget 0).2.1 with ⟨⟨sc', hne', hc'⟩, hf'⟩
            exact ⟨⟨sc', by simp only [s1', t1', hne'], hc'⟩, hf'⟩
          have hnc := shareMemOp_ret_clock op reg ad s1 next ffi retB hp
          have hni' : noInstall t1'.code := by
            have hce : targetNext.code = t1.code := by
              have h2 := (htarget 0).1
              have hcl := shareMemOp_code op reg ad _ _ _ h2
              simpa using hcl
            simpa only [t1', hce] using hni
          obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
            ih s1'.clock (by change next.clock < clock; omega) s1' t1' res s2 rfl heval hne hrel' hni'
          have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hskipEv
          have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
          have hnz : t1.clock + extra ≠ 0 := by omega
          have htc : targetNext.clock = next.clock := by
            rcases (htarget 0).2.1 with ⟨⟨_, hne', _⟩, _⟩; rw [hne']
          have hlookup0 : shareMemOp op reg ad { t1 with pc := t1.pc + count } = some (.ret ffi retB, targetNext) := by
            simpa only [Nat.add_comm count t1.pc] using (htarget 0).1
          have hlookup : shareMemOp op reg ad { t1 with pc := t1.pc + count, clock := t1.clock + extra } =
              some (.ret ffi retB, { targetNext with clock := next.clock + extra }) := by
            have hadd := (shareMemOpAddClockSame { t1 with pc := t1.pc + count } op reg ad extra ffi retB targetNext
              { name := .sharedMem .mappedRead, configuration := [], bytes := [], outcome := .failed } targetNext).2.1
              ⟨htclock, hlookup0⟩
            simpa only [Nat.add_comm extra t1.clock, htc, Nat.add_comm extra next.clock] using hadd
          refine ⟨extra + count, t2, ?_, hffi, ?_⟩
          · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
            simp only [asmFetch, halign]
            split
            · rename_i heq; rw [hlookup] at heq; cases heq
            · rename_i _ _ heq; rw [hlookup] at heq; cases heq
            · rename_i _ _ next2 heq
              rw [hlookup] at heq; simp only [Option.some.injEq, Prod.mk.injEq] at heq
              obtain ⟨_, rfl⟩ := heq; exact hrun
          · conv_lhs => rw [labRvCost, if_neg hc, hf]; dsimp only
            rw [hsclock, ← Nat.add_assoc, hskipCost]
            conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign]
            split
            · rename_i heq; rw [hp] at heq; cases heq
            · rename_i _ _ heq; rw [hp] at heq; cases heq
            · rename_i _ _ next1 heq1
              rw [hp] at heq1; simp only [Option.some.injEq, Prod.mk.injEq] at heq1
              obtain ⟨_, rfl⟩ := heq1
              split
              · rename_i heq2; rw [hlookup] at heq2; cases heq2
              · rename_i _ _ heq2; rw [hlookup] at heq2; cases heq2
              · rename_i _ _ next2 heq2
                rw [hlookup] at heq2; simp only [Option.some.injEq, Prod.mk.injEq] at heq2
                obtain ⟨_, rfl⟩ := heq2
                change 1 + labRvCost s1' ≤ 1 + labRvCost { t1' with clock := s1'.clock + extra }
                omega
    | labAsm a w bytes len =>
      cases a with
      | halt =>
        rw [evaluate, if_neg hc, hf] at heval
        cases hv : s1.regs s1.ptrReg with
        | loc _ _ => simp only [hv] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word val =>
          simp only [hv] at heval
          have htv : t1.regs t1.ptrReg = .word val := by rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs] at hv; exact hv
          have hrun := allSkipsEvaluate count t1 ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hrun
          have hsc := allSkips_labRvCost count t1 hskips hfailed
          split at heval <;> (
            obtain ⟨rfl, rfl⟩ := Prod.mk.inj heval
            refine ⟨count, { t1 with pc := t1.pc + count }, ?_, ?_, ?_⟩
            · rw [hsclock, hrun, evaluate, if_neg htclock]; simp only [asmFetch, halign, htv]
              split_ifs <;> simp_all
            · rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs]
            · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hv]
              rw [hsclock, hsc]
              conv_rhs => rw [labRvCost, if_neg htclock]; simp only [asmFetch, halign, htv])
      | locValue reg lab =>
        rw [evaluate, if_neg hc, hf] at heval
        cases hp : getPcValue lab s1 with
        | none => simp only [hp, ↓reduceIte] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some pc =>
          simp only [hp, reduceCtorEq, ↓reduceIte] at heval
          obtain ⟨pc0, hpc0, -⟩ := getPcValueFilterEq lab s1 t1 hrel pc hp
          rcases hrel with ⟨⟨sc, hs_eq, hcomp⟩, _⟩
          have hadj := adjustPcAllSkips count t1.pc t1.code hskips
          let s1' := incPc (decClock (updReg reg (labToLoc lab) s1))
          let t1' := incPc (decClock (updReg reg (labToLoc lab) { t1 with pc := t1.pc + count }))
          have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
            refine ⟨⟨sc, ?_, hcomp⟩, hfailed⟩
            simp only [s1', t1', hs_eq, incPc, decClock, updReg, ← hadj]
          obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
            ih s1'.clock (by simp [s1', incPc, decClock, updReg]; omega) s1' t1' res s2 rfl heval hne hrel' hni
          have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hskipEv
          have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
          have hnz : t1.clock + extra ≠ 0 := by omega
          have hgp' : getPcValue lab { t1 with pc := t1.pc + count, clock := t1.clock + extra } = some pc0 := hpc0
          have hst : incPc (decClock (updReg reg (labToLoc lab) { t1 with pc := t1.pc + count, clock := t1.clock + extra })) =
              { t1' with clock := s1'.clock + extra } := by
            simp only [t1', s1', incPc, decClock, updReg, hsclock]; congr 1; omega
          refine ⟨extra + count, t2, ?_, hffi, ?_⟩
          · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
            simp only [asmFetch, halign, hgp', reduceCtorEq, ↓reduceIte, hst]; exact hrun
          · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hp, reduceCtorEq, ↓reduceIte]
            rw [hsclock, ← Nat.add_assoc, hskipCost]
            conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, hgp', reduceCtorEq, ↓reduceIte, hst]
            dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
      | jump lab =>
        rw [evaluate, if_neg hc, hf] at heval
        cases hp : getPcValue lab s1 with
        | none => simp only [hp] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some pc =>
          simp only [hp] at heval
          obtain ⟨pc0, hpc0, hadj⟩ := getPcValueFilterEq lab s1 t1 hrel pc hp
          let s1' := updPc pc (decClock s1)
          let t1' := updPc pc0 (decClock t1)
          have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
            rcases hrel with ⟨⟨sc, rfl, hcomp⟩, hf0⟩
            exact ⟨⟨sc, by simp [s1', t1', updPc, decClock, hadj], hcomp⟩, hf0⟩
          obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
            ih s1'.clock (by simp [s1', updPc, decClock]; omega) s1' t1' res s2 rfl heval hne hrel' hni
          have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hskipEv
          have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
          have hnz : t1.clock + extra ≠ 0 := by omega
          have hgp' : getPcValue lab { t1 with pc := t1.pc + count, clock := t1.clock + extra } = some pc0 := hpc0
          have hst : updPc pc0 (decClock { t1 with pc := t1.pc + count, clock := t1.clock + extra }) =
              { t1' with clock := s1'.clock + extra } := by
            simp only [t1', s1', updPc, decClock, hsclock]; congr 1; omega
          refine ⟨extra + count, t2, ?_, hffi, ?_⟩
          · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
            simp only [asmFetch, halign, hgp', hst]; exact hrun
          · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hp]
            rw [hsclock, ← Nat.add_assoc, hskipCost]
            conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, hgp', hst]
            dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
      | jumpCmp cmp reg op lab =>
        rw [evaluate, if_neg hc, hf] at heval
        have hcmpEq : wordSemWordCmp cmp (s1.regs reg) (regImm op s1) =
            wordSemWordCmp cmp (t1.regs reg) (regImm op t1) := by
          rcases hrel with ⟨⟨_, hs, _⟩, _⟩; rw [hs]; cases op <;> rfl
        cases hcmp : wordSemWordCmp cmp (s1.regs reg) (regImm op s1) with
        | none => simp only [hcmp] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some b =>
          have htcmp : wordSemWordCmp cmp (t1.regs reg) (regImm op { t1 with pc := t1.pc + count, clock := t1.clock + 0 }) = some b := by
            have : regImm op { t1 with pc := t1.pc + count, clock := t1.clock + 0 } = regImm op t1 := by cases op <;> rfl
            rw [this, ← hcmpEq, hcmp]
          cases b with
          | false =>
            simp only [hcmp] at heval
            rcases hrel with ⟨⟨sc, hs_eq, hcomp⟩, _⟩
            have hadj := adjustPcAllSkips count t1.pc t1.code hskips
            let s1' := incPc (decClock s1)
            let t1' := incPc (decClock { t1 with pc := t1.pc + count })
            have hrel' : LabFilter.Proofs.stateRel s1' t1' :=
              ⟨⟨sc, by simp only [s1', t1', hs_eq, incPc, decClock, ← hadj], hcomp⟩, hfailed⟩
            obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
              ih s1'.clock (by simp [s1', incPc, decClock]; omega) s1' t1' res s2 rfl heval hne hrel' hni
            have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
            simp only [Nat.add_zero] at hskipEv
            have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
            have hnz : t1.clock + extra ≠ 0 := by omega
            have htcmp' : wordSemWordCmp cmp (t1.regs reg) (regImm op { t1 with pc := t1.pc + count, clock := t1.clock + extra }) = some false := by
              have : regImm op { t1 with pc := t1.pc + count, clock := t1.clock + extra } = regImm op t1 := by cases op <;> rfl
              rw [this, ← hcmpEq, hcmp]
            have hst : incPc (decClock { t1 with pc := t1.pc + count, clock := t1.clock + extra }) =
                { t1' with clock := s1'.clock + extra } := by
              simp only [t1', s1', incPc, decClock, hsclock]; congr 1; omega
            refine ⟨extra + count, t2, ?_, hffi, ?_⟩
            · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
              simp only [asmFetch, halign, htcmp', hst]; exact hrun
            · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hcmp]
              rw [hsclock, ← Nat.add_assoc, hskipCost]
              conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, htcmp', hst]
              dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
          | true =>
            simp only [hcmp] at heval
            cases hp : getPcValue lab s1 with
            | none => simp only [hp] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
            | some pc =>
              simp only [hp] at heval
              obtain ⟨pc0, hpc0, hadj⟩ := getPcValueFilterEq lab s1 t1 hrel pc hp
              let s1' := updPc pc (decClock s1)
              let t1' := updPc pc0 (decClock t1)
              have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
                rcases hrel with ⟨⟨sc, rfl, hcomp⟩, hf0⟩
                exact ⟨⟨sc, by simp [s1', t1', updPc, decClock, hadj], hcomp⟩, hf0⟩
              obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
                ih s1'.clock (by simp [s1', updPc, decClock]; omega) s1' t1' res s2 rfl heval hne hrel' hni
              have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
              simp only [Nat.add_zero] at hskipEv
              have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
              have hnz : t1.clock + extra ≠ 0 := by omega
              have htcmp' : wordSemWordCmp cmp (t1.regs reg) (regImm op { t1 with pc := t1.pc + count, clock := t1.clock + extra }) = some true := by
                have : regImm op { t1 with pc := t1.pc + count, clock := t1.clock + extra } = regImm op t1 := by cases op <;> rfl
                rw [this, ← hcmpEq, hcmp]
              have hgp' : getPcValue lab { t1 with pc := t1.pc + count, clock := t1.clock + extra } = some pc0 := hpc0
              have hst : updPc pc0 (decClock { t1 with pc := t1.pc + count, clock := t1.clock + extra }) =
                  { t1' with clock := s1'.clock + extra } := by
                simp only [t1', s1', updPc, decClock, hsclock]; congr 1; omega
              refine ⟨extra + count, t2, ?_, hffi, ?_⟩
              · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
                simp only [asmFetch, halign, htcmp', hgp', hst]; exact hrun
              · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hcmp, hp]
                rw [hsclock, ← Nat.add_assoc, hskipCost]
                conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, htcmp', hgp', hst]
                dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
      | call lab =>
        rw [evaluate, if_neg hc, hf] at heval
        cases hp : getPcValue lab s1 with
        | none => simp only [hp] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some pc =>
          simp only [hp] at heval
          cases hrl : getRetLoc (resultWidth := 64) s1 with
          | none => simp only [hrl] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
          | some loc =>
            simp only [hrl] at heval
            obtain ⟨pc0, hpc0, hadj⟩ := getPcValueFilterEq lab s1 t1 hrel pc hp
            have htrl : getRetLoc (resultWidth := 64) { t1 with pc := t1.pc + count } = some loc := by
              rcases hrel with ⟨⟨_, hs, _⟩, _⟩
              rw [hs] at hrl
              exact (getLabAfterAdjust t1.pc t1.code count hskips).trans hrl
            let s1' := updPc pc (decClock (updReg s1.linkReg loc s1))
            let t1' := updPc pc0 (decClock (updReg t1.linkReg loc t1))
            have hrel' : LabFilter.Proofs.stateRel s1' t1' := by
              rcases hrel with ⟨⟨sc, rfl, hcomp⟩, hf0⟩
              exact ⟨⟨sc, by simp [s1', t1', updPc, decClock, updReg, hadj], hcomp⟩, hf0⟩
            obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
              ih s1'.clock (by simp [s1', updPc, decClock, updReg]; omega) s1' t1' res s2 rfl heval hne hrel' hni
            have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
            simp only [Nat.add_zero] at hskipEv
            have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
            have hnz : t1.clock + extra ≠ 0 := by omega
            have hgp' : getPcValue lab { t1 with pc := t1.pc + count, clock := t1.clock + extra } = some pc0 := hpc0
            have htrl' : getRetLoc (resultWidth := 64) { t1 with pc := t1.pc + count, clock := t1.clock + extra } = some loc := htrl
            have hst : updPc pc0 (decClock (updReg t1.linkReg loc { t1 with pc := t1.pc + count, clock := t1.clock + extra })) =
                { t1' with clock := s1'.clock + extra } := by
              simp only [t1', s1', updPc, decClock, updReg, hsclock]; congr 1; omega
            refine ⟨extra + count, t2, ?_, hffi, ?_⟩
            · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
              simp only [asmFetch, halign, hgp', htrl', hst]; exact hrun
            · conv_lhs => rw [labRvCost, if_neg hc, hf]; simp only [hp, hrl]
              rw [hsclock, ← Nat.add_assoc, hskipCost]
              conv_rhs => rw [labRvCost, if_neg hnz]; simp only [asmFetch, halign, hgp', htrl', hst]
              dsimp only [s1'] at hcost ⊢; (try simp only [hsclock] at hcost ⊢); omega
      | install =>
        exact (hni (t1.pc + count) w bytes len halign).elim
      | callFFI fn =>
        rw [evaluate, if_neg hc, hf] at heval
        rcases hrel with ⟨⟨sc, hs_eq, hcomp⟩, _⟩
        cases h1 : t1.regs t1.lenReg with
        | loc _ _ => simp only [hs_eq, h1] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word length =>
        cases h2 : t1.regs t1.ptrReg with
        | loc _ _ => simp only [hs_eq, h1, h2] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word start =>
        cases h3 : t1.regs t1.len2Reg with
        | loc _ _ => simp only [hs_eq, h1, h2, h3] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word length2 =>
        cases h4 : t1.regs t1.ptr2Reg with
        | loc _ _ => simp only [hs_eq, h1, h2, h3, h4] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | word start2 =>
        cases h5 : t1.regs t1.linkReg with
        | word _ => simp only [hs_eq, h1, h2, h3, h4, h5] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | loc sid lid =>
        simp only [hs_eq, h1, h2, h3, h4, h5] at heval
        cases hr1 : readBytearrayWordHOL start length.toNat (memLoadByteAuxExact t1.memory t1.memDomain t1.be) with
        | none => simp only [hr1] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some conf =>
        cases hr2 : readBytearrayWordHOL start2 length2.toNat (memLoadByteAuxExact t1.memory t1.memDomain t1.be) with
        | none => simp only [hr1, hr2] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some bs =>
        cases hloc : locToPc sid lid (filterSkip t1.code) with
        | none => simp only [hr1, hr2, hloc] at heval; exact absurd (Prod.mk.inj heval).1.symm hne
        | some pc =>
        simp only [hr1, hr2, hloc] at heval
        obtain ⟨pc0, hpc0, hadj⟩ := locToPcEqSome sid lid t1.code pc hloc
        cases hcall : callFFIHOL t1.ffi (.extCall fn) conf bs with
        | final o =>
          simp only [hcall] at heval
          obtain ⟨rfl, rfl⟩ := Prod.mk.inj heval
          have hrun := allSkipsEvaluate count t1 ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hrun
          have hsc := allSkips_labRvCost count t1 hskips hfailed
          refine ⟨count, { t1 with pc := t1.pc + count }, ?_, rfl, ?_⟩
          · rw [hsclock, hrun, evaluate, if_neg htclock]
            simp only [asmFetch, halign, h1, h2, h3, h4, h5, hr1, hr2, hpc0, hcall]
          · conv_lhs => rw [labRvCost, if_neg hc, hf]
            simp only [hs_eq, h1, h2, h3, h4, h5, hr1, hr2, hloc, hcall]
            rw [hsc]
            conv_rhs => rw [labRvCost, if_neg htclock]
            simp only [asmFetch, halign, h1, h2, h3, h4, h5, hr1, hr2, hpc0, hcall]
            exact le_rfl
        | ret ffi retB =>
          simp only [hcall] at heval
          let s1' : LabSem.State 64 C F := { s1 with
            memory := writeBytearrayExact start2 retB t1.memory t1.memDomain t1.be,
            ffi := ffi, ioRegs := holShiftSeq 1 t1.ioRegs, ioFpRegs := holShiftSeq 1 t1.ioFpRegs,
            regs := fun r => getRegValue (t1.ioRegs 0 (.extCall fn) r) (t1.regs r) WordLocW.word,
            fpRegs := fun r => t1.ioFpRegs 0 r, pc := pc, clock := t1.clock - 1 }
          let t1' : LabSem.State 64 C F := { t1 with
            memory := writeBytearrayExact start2 retB t1.memory t1.memDomain t1.be,
            ffi := ffi, ioRegs := holShiftSeq 1 t1.ioRegs, ioFpRegs := holShiftSeq 1 t1.ioFpRegs,
            regs := fun r => getRegValue (t1.ioRegs 0 (.extCall fn) r) (t1.regs r) WordLocW.word,
            fpRegs := fun r => t1.ioFpRegs 0 r, pc := pc0, clock := t1.clock - 1 }
          have heval' : evaluate s1' = (res, s2) := by
            simpa only [s1', hs_eq] using heval
          have hrel' : LabFilter.Proofs.stateRel s1' t1' :=
            ⟨⟨sc, by simp only [s1', t1', hs_eq, hadj], hcomp⟩, hfailed⟩
          obtain ⟨extra, t2, hrun, hffi, hcost⟩ :=
            ih s1'.clock (by change t1.clock - 1 < clock; omega) s1' t1' res s2 rfl heval' hne hrel' hni
          have hskipEv := allSkipsEvaluate count { t1 with clock := t1.clock + extra } ⟨hskips, hfailed⟩ 0
          simp only [Nat.add_zero] at hskipEv
          have hskipCost := allSkips_labRvCost_clock count extra t1 hskips hfailed
          have hnz : t1.clock + extra ≠ 0 := by omega
          have hst : { t1 with
              memory := writeBytearrayExact start2 retB t1.memory t1.memDomain t1.be,
              ffi := ffi, ioRegs := holShiftSeq 1 t1.ioRegs, ioFpRegs := holShiftSeq 1 t1.ioFpRegs,
              regs := fun r => getRegValue (t1.ioRegs 0 (.extCall fn) r) (t1.regs r) WordLocW.word,
              fpRegs := fun r => t1.ioFpRegs 0 r, pc := pc0, clock := t1.clock + extra - 1 } =
              { t1' with clock := s1'.clock + extra } := by
            simp only [t1', s1']; congr 1; omega
          refine ⟨extra + count, t2, ?_, hffi, ?_⟩
          · rw [hsclock, ← Nat.add_assoc, hskipEv, evaluate, if_neg hnz]
            simp only [asmFetch, halign, h1, h2, h3, h4, h5, hr1, hr2, hpc0, hcall, hst]; exact hrun
          · conv_lhs => rw [labRvCost, if_neg hc, hf]
            simp only [hs_eq, h1, h2, h3, h4, h5, hr1, hr2, hloc, hcall]
            rw [← Nat.add_assoc, hskipCost]
            conv_rhs => rw [labRvCost, if_neg hnz]
            simp only [asmFetch, halign, h1, h2, h3, h4, h5, hr1, hr2, hpc0, hcall, hst]
            simp only [s1', hs_eq] at hcost ⊢; omega

/-- Weighted `filter_halt`: an unfiltered halting run at clock `K` is matched by the filtered
run at clock `K` with `labRvCost { s with clock := K } ≤ labRvCost { t with clock := K }`. -/
theorem filter_halt_rv {C F : Type} (s t : LabSem.State 64 C F)
    (hr : LabFilter.Proofs.stateRel s t) (hni : noInstall t.code)
    (K : Nat) {o : HolOutcome} {t' : LabSem.State 64 C F}
    (ht : evaluate { t with clock := K } = (.halt o, t')) :
    ∃ s', evaluate { s with clock := K } = (.halt o, s') ∧ s'.ffi = t'.ffi ∧
      labRvCost { s with clock := K } ≤ labRvCost { t with clock := K } := by
  have hrc : LabFilter.Proofs.stateRel { s with clock := K } { t with clock := K } := by
    rcases hr with ⟨⟨compile, hs, hcomp⟩, hf⟩
    subst s; exact ⟨⟨compile, rfl, hcomp⟩, hf⟩
  rcases hse : evaluate { s with clock := K } with ⟨rs, s'⟩
  have hne : rs ≠ .error := by
    obtain ⟨extra, next, he, -⟩ := LabFilter.Proofs.filterCorrect { s with clock := K }
      { t with clock := K } rs s' ⟨hse, hrc, hrc.2⟩
    have hadd := evaluateAddClock { t with clock := K } (.halt o) t' extra ⟨ht, by simp⟩
    have he' : evaluate { t with clock := K + extra } = (rs, next) := by simpa using he
    have hadd' : evaluate { t with clock := K + extra } = (.halt o, { t' with clock := t'.clock + extra }) := by
      simpa using hadd
    rw [hadd'] at he'; cases (Prod.mk.inj he').1; simp
  obtain ⟨extra, next, he, hf, hcost⟩ := filterCorrectW { s with clock := K } { t with clock := K }
    rs s' hse hne hrc hni
  have hadd := evaluateAddClock { t with clock := K } (.halt o) t' extra ⟨ht, by simp⟩
  have he' : evaluate { t with clock := K + extra } = (rs, next) := by simpa using he
  have hadd' : evaluate { t with clock := K + extra } = (.halt o, { t' with clock := t'.clock + extra }) := by
    simpa using hadd
  rw [hadd'] at he'
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj he'
  have hcostEq : labRvCost { t with clock := K + extra } = labRvCost { t with clock := K } :=
    labRvCost_addClock { t with clock := K } (.halt o) t' extra ht (by simp)
  exact ⟨s', rfl, hf, by simpa only [hcostEq] using hcost⟩

/-- Weighted `semanticsCompile_halt_bounded`: a halting LabSem run from `labst` at clock `K`
is matched by a halting RISC-V target run within `labRvCost { labst with clock := K } + 1` steps. -/
theorem semanticsCompile_halt_rvBounded {F : Type}
    (mc : MachineConfig 64 riscv_state RiscVProjection) (htarget : mc.target = riscvTarget)
    (ffi : HolFfiState F) (ms : riscv_state)
    (code : LabProgHOL 64) (asmConf : AsmConfigExact 64) (c cNext : LabToTarget.Config)
    (bytes : List (BitVec 8)) (cbspace i : Nat) (t : AsmState 64)
    (m : BitVec 64 → WordLocW 64) (dm sdm : BitVec 64 → Bool)
    (coracle : Nat → LabToTarget.Config × LabProgHOL 64)
    (h : mcConfOk mc ∧
      (noShareMemInst code → compilerOracleOk coracle cNext.labels bytes.length asmConf mc.ffiNames) ∧
      goodCode asmConf c.labels code ∧
      asmConf = mc.target.config ∧ c.labels = .ln ∧ c.pos = 0 ∧
      compile asmConf c code = some (bytes, cNext) ∧ cNext.ffiNames = some mc.ffiNames ∧
      goodInitState mc ms bytes cbspace t m dm sdm ∧
      mmioPcsMinIndex mc.ffiNames = some i ∧
      cNext.shmemExtra.map (fun rec => (mc.target.getPc ms).toNat + rec.entryPc) =
        (mc.ffiEntryPcs.map BitVec.toNat).drop i ∧
      mc.mmioInfo = List.zip ((List.range cNext.shmemExtra.length).map (fun index => index + i))
        (cNext.shmemExtra.map (fun rec => (rec.nbytes,
          HolAddr.addr rec.addrReg (BitVec.ofNat 64 rec.addrOff), rec.reg,
          BitVec.ofNat 64 rec.exitPc + mc.target.getPc ms))) ∧
      noInstallOrNoShareMem code mc.ffiNames ∧
      cbspace + bytes.length + ffiOffset * (i + 3) < 2 ^ 64 ∧
      (∀ ffis, c.ffiNames = some ffis → ∀ name ∈ ffis, ∃ s, name = .extCall s))
    (hni : noInstall code)
    (hW : ∀ code2 labs, removeLabels c.initClock mc.target.config 0 .ln (labFfis c code)
      (filterSkip code) = some (code2, labs) → LinesWeightOk code2)
    (K : Nat) (o : HolOutcome) (t3 : LabSem.State 64 LabToTarget.Config F)
    (hev : evaluate { makeInit mc ffi t m (fun a => dm a && holByteAligned a)
        (fun a => sdm a && holByteAligned a) ms code (compile asmConf)
        (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace coracle with clock := K } =
      (.halt o, t3)) :
    ∃ (N : Nat) (ms' : riscv_state),
      N ≤ labRvCost { makeInit mc ffi t m (fun a => dm a && holByteAligned a)
        (fun a => sdm a && holByteAligned a) ms code (compile asmConf)
        (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace coracle with clock := K } + 1 ∧
      evaluateTargetHOL mc ffi N ms = (.halt o, ms', t3.ffi) := by
  obtain ⟨hmc, horacle, hgood, hasm, hlabs, hpos, hcompile, hffi, hinit, hboundary,
    hentries, hmmio, hsafe, hbound, hprovided⟩ := h
  subst hasm
  have hw : goodDimindex 64 := hmc.1
  let initial := makeInit mc ffi t m dm sdm ms code (compile mc.target.config)
    (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace coracle
  have e1 : ({ makeInit mc ffi t m (fun a => dm a && holByteAligned a)
        (fun a => sdm a && holByteAligned a) ms code (compile mc.target.config)
        (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace coracle with clock := K } :
        LabSem.State 64 LabToTarget.Config F) =
      alignDm (alignSdm { initial with clock := K }) := rfl
  have hcostAlign : labRvCost (alignDm (alignSdm { initial with clock := K })) =
      labRvCost { initial with clock := K } := by
    rw [labRvCost_alignDM hw, labRvCost_alignSDM hw]
  rw [e1, evaluateAlignDM hw] at hev
  rcases h1 : evaluate (alignSdm { initial with clock := K }) with ⟨r1, n1⟩
  rw [h1] at hev; simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
  rw [evaluateAlignSDM hw] at h1
  rcases h2 : evaluate { initial with clock := K } with ⟨r2, n2⟩
  rw [h2] at h1; simp only [Prod.mk.injEq] at h1; obtain ⟨rfl, rfl⟩ := h1
  let filtered := makeInit mc ffi t m dm sdm ms (filterSkip code) (compileLab mc.target.config)
    (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace
    (fun n => ((coracle n).1, filterSkip (coracle n).2))
  have hrel : LabFilter.Proofs.stateRel filtered initial := by
    have hadj : adjustPc initial.pc initial.code = initial.pc := by
      show adjustPc 0 code = 0; rw [adjustPc.eq_def]; simp
    refine ⟨⟨compileLab mc.target.config, ?_, rfl⟩, rfl⟩
    rw [hadj]; rfl
  obtain ⟨z, hz, hzffi, hfiltCost⟩ := filter_halt_rv filtered initial hrel hni K h2
  -- Extract `removeLabels` output from `hcompile`, identically to `Assembly/LabTarget.lean`
  have hcomp := hcompile
  simp only [compile, compileLab, hlabs, hpos] at hcomp
  generalize hchoice : (match c.ffiNames with
    | some names => (names, listSubset (findFfiNames (filterSkip code)) names)
    | none => (findFfiNames (filterSkip code), true)) = choice at hcomp
  rcases choice with ⟨ffis, ffisOk⟩
  have hffisEq : ffis = labFfis c code := by
    cases hcfg : c.ffiNames with
    | none => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; simp [labFfis, hcfg]
    | some supplied => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; simp [labFfis, hcfg]
  let finish (names : List HolFfiName) (ok : Bool) :=
    if ok then
      match removeLabels c.initClock mc.target.config 0 .ln names (filterSkip code) with
      | none => none
      | some (output, labs) =>
          let (newNames, info) := getShmemInfo output 0 [] []
          some (progToBytes output, { c with
            labels := labs, pos := (progToBytes output).length + 0,
            secPosLen := getSymbols 0 output, ffiNames := some (names ++ newNames), shmemExtra := info })
    else none
  have hfinished : finish ffis ffisOk = some (bytes, cNext) := by
    cases hcfg : c.ffiNames with
    | none =>
      simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1, ← hchoice.2]
      cases hr : removeLabels c.initClock mc.target.config 0 .ln (findFfiNames (filterSkip code)) (filterSkip code) <;>
        simpa only [finish, hcfg, hr] using hcomp
    | some supplied =>
      simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1, ← hchoice.2]
      cases hr : removeLabels c.initClock mc.target.config 0 .ln supplied (filterSkip code) <;>
        simpa only [finish, hcfg, hr] using hcomp
  dsimp only [finish] at hfinished
  by_cases hok : ffisOk = true
  · simp only [hok, ↓reduceIte] at hfinished
    cases hremove : removeLabels c.initClock mc.target.config 0 .ln ffis (filterSkip code) with
    | none => simp only [hremove, reduceCtorEq] at hfinished
    | some output =>
      rcases output with ⟨code2, labs⟩
      simp only [hremove] at hfinished
      cases hinfo : getShmemInfo code2 0 [] [] with
      | mk newNames info =>
        simp only [hinfo, Option.some.injEq, Prod.mk.injEq] at hfinished
        obtain ⟨rfl, rfl⟩ := hfinished
        have hnames : mc.ffiNames = ffis ++ newNames := by simpa only [Option.some.injEq] using hffi.symm
        have hffis : ∀ name ∈ ffis, ∃ s, name = HolFfiName.extCall s := by
          cases hcfg : c.ffiNames with
          | none => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; exact findFfiNamesEvery (filterSkip code) _ rfl
          | some supplied => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; exact hprovided supplied hcfg
        have hnew : ∀ name ∈ newNames, ∀ s, name ≠ HolFfiName.extCall s := by
          obtain ⟨suffix, heq, hshared⟩ := getShmemInfo_mappedNames code2 0 [] [] newNames info hinfo
          simp only [List.nil_append] at heq; rw [heq]
          intro name hmem s; obtain ⟨op, rfl⟩ := hshared name hmem; intro heq'; cases heq'
        have hb : mmioPcsMinIndex mc.ffiNames = some ffis.length := by
          rw [hnames]; exact mmioPcsMinIndex_append newNames ffis ⟨hnew, hffis⟩
        have hilen : i = ffis.length := Option.some.inj (hboundary.symm.trans hb)
        have htake : mc.ffiNames.take i = ffis := by rw [hnames, hilen, List.take_append_length]
        have hdrop : mc.ffiNames.drop i = newNames := by rw [hnames, hilen, List.drop_append_length]
        have hsubset : listSubset (findFfiNames (filterSkip code)) ffis = true := by
          cases hcfg : c.ffiNames with
          | none => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; exact listSubsetRefl _
          | some supplied => simp only [hcfg, Prod.mk.injEq] at hchoice; rw [← hchoice.1]; exact hchoice.2.trans hok
        have hnoShare : noShareMemInst (filterSkip code) →
            compilerOracleOk (fun n => ((coracle n).1, filterSkip (coracle n).2)) labs
              (progToBytes code2).length mc.target.config mc.ffiNames := by
          intro hns
          obtain ⟨hall, hzero⟩ := horacle ((noShareMemFilterSkip code).mp hns)
          refine ⟨?_, hzero⟩
          intro n
          exact ⟨goodCodeFiltered' _ _ _ (hall n).1,
            (noShareMemFilterSkip (coracle n).2).mpr (hall n).2⟩
        have hremove' : removeLabels c.initClock mc.target.config 0 .ln (mc.ffiNames.take i) (filterSkip code) =
            some (code2, labs) := by rw [htake]; exact hremove
        have hsubset' : listSubset ((findFfiNames (filterSkip code)).filter
            (fun x => match x with | .extCall _ => true | _ => false)) (mc.ffiNames.take i) = true := by
          rw [htake]
          simp only [listSubset, List.all_eq_true, decide_eq_true_eq] at hsubset ⊢
          intro name hmem
          exact hsubset name (List.mem_filter.mp hmem).1
        have hmmio' : mc.mmioInfo = List.zip ((List.range (info.map (fun rec => { rec with
            entryPc := (mc.target.getPc ms).toNat + rec.entryPc,
            exitPc := (mc.target.getPc ms).toNat + rec.exitPc })).length).map (fun index => index + i))
            ((info.map (fun rec => { rec with
              entryPc := (mc.target.getPc ms).toNat + rec.entryPc,
              exitPc := (mc.target.getPc ms).toNat + rec.exitPc })).map (fun rec => (rec.nbytes,
              HolAddr.addr rec.addrReg (BitVec.ofNat 64 rec.addrOff), rec.reg, BitVec.ofNat 64 rec.exitPc))) := by
          simpa only [List.length_map, List.map_map, Function.comp_def, BitVec.ofNat_add,
            BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_comm] using hmmio
        have hW2 : LinesWeightOk code2 := hW code2 labs (by rwa [← hffisEq])
        have hgoodNat : goodCode mc.target.config (.ln : Spt (Spt Nat)) code := by
          simpa only [hlabs] using hgood
        have hstart : startPcOk mc (mc.target.getPc ms) := by
          rw [← hinit.2.2.1]; exact hinit.2.2.2.1
        obtain ⟨N, ms', hN, hrun⟩ := makeInit_riscv_labHalt_target_rvBounded (G := Nat) mc htarget ms ffi
          (filterSkip code) code2 labs c.initClock i cbspace t m dm sdm
          (fun n => ((coracle n).1, filterSkip (coracle n).2)) newNames info
          (info.map (fun rec => { rec with
            entryPc := (mc.target.getPc ms).toNat + rec.entryPc,
            exitPc := (mc.target.getPc ms).toNat + rec.exitPc }))
          (noInstall_filterSkip code hni) hW2
          ⟨goodCodeFiltered' mc.target.config (.ln : Spt (Spt Nat)) code hgoodNat, hmc, hnoShare,
            hsubset', hremove', hinit, hinfo, rfl, hdrop, hboundary,
            by simpa only [List.map_map, Function.comp_def] using hentries, hmmio',
            noInstallOrNoShareMemFilterSkip code mc.ffiNames hsafe,
            bufferNotFfi' mc (mc.target.getPc ms) (progToBytes code2).length cbspace i hstart hboundary hbound⟩
          K o z hz
        change N ≤ labRvCost { filtered with clock := K } + 1 at hN
        refine ⟨N, ms', ?_, ?_⟩
        · rw [e1, hcostAlign]; omega
        · rw [hrun N le_rfl, hzffi]; rfl
  · simp only [hok] at hfinished; cases hfinished

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.allSkips_labRvCost
#print axioms InitECandidate.Solver.RvBound.filterCorrectW
#print axioms InitECandidate.Solver.RvBound.filter_halt_rv
#print axioms InitECandidate.Solver.RvBound.semanticsCompile_halt_rvBounded
