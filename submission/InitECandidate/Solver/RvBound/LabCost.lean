import InitECandidate.Solver.EncoderBound
import Flapjack.Compiler.Backend.LabSem.Evaluate
import Flapjack.Compiler.Backend.LabProps.EvaluateAddClock
import Flapjack.Compiler.Backend.LabProps.DomainAlignmentDmEvaluate
import Flapjack.Compiler.Backend.LabProps.DomainAlignmentSdmEvaluate
import Flapjack.Compiler.Backend.LabToTarget.EncodingValidity
import Flapjack.Compiler.Backend.LabToTarget.PositionAppend

/-!
# RISC-V-weighted LabSem cost (`labRvCost`) and per-line byte bounds (`LinesWeightOk`)

Instead of charging every executed LabSem line the global worst-case line size (`24 / 4 = 6`
RISC-V instructions), we charge each LabSem line its exact syntactic RISC-V step weight
`lineWeight line`:

* `.asm (.asmi (.inst .skip))` (the image of `StackLang.tick`, deleted by `LabFilter.filterSkip`): `0`
* `.asm (.asmi (.inst i))`: `(riscvAst (.inst i)).length` (`1` for arithmetic/mem, `1/2/6` for const)
* `.asm (.asmi (.jumpReg _))`: `1`
* `.asm (.shareMem _ _ _)`: `1`
* `.labAsm (.jump _)`, `.jumpCmp`, `.locValue`, `.halt`: `2`
* `.labAsm (.callFFI _)`: `3` (at most 2 for the jump + 1 for the FFI transition)
* all other lines (`cbw`, `call`, `install`): `6`.

`labRvCost s` sums `lineWeight` over the exact execution trace of `LabSem.evaluate s`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.RiscV.L3 Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.LabLang
open Flapjack.Compiler.Backend.LabSem Flapjack.Compiler.Backend.LabProps
open Flapjack.Compiler.Backend.LabToTarget
open InitECandidate.Solver.EncoderBound

/-- Per-instruction RISC-V step weight for `HolAsm 64` (`0` for `.inst .skip`). -/
def asmWeight : HolAsm 64 → Nat
  | .inst .skip => 0
  | .inst i => (riscvAst (.inst i)).length
  | .jumpReg _ => 1
  | _ => 6

/-- Per-line RISC-V step weight for a `LabLang.Line 64`. Depends only on the line's
instruction shape (independent of `w`, `bytes`, `len`), so it is invariant under
`removeLabels` / `lineSimilar`. -/
def lineWeight : LabLineHOL 64 → Nat
  | .label _ _ _ => 0
  | .asm (.asmi a) _ _ => asmWeight a
  | .asm (.shareMem _ _ _) _ _ => 1
  | .asm (.cbw _ _) _ _ => 6
  | .labAsm (.jump _) _ _ _ => 2
  | .labAsm (.jumpCmp _ _ _ _) _ _ _ => 2
  | .labAsm (.locValue _ _) _ _ _ => 2
  | .labAsm (.callFFI _) _ _ _ => 3
  | .labAsm .halt _ _ _ => 2
  | .labAsm _ _ _ _ => 6

theorem lineWeight_skip (bytes : List (BitVec 8)) (n : Nat) :
    lineWeight (.asm (.asmi (.inst .skip)) bytes n) = 0 := rfl

theorem lineWeight_of_lineSimilar {l1 l2 : LabLineHOL 64} (h : lineSimilar l1 l2) :
    lineWeight l1 = lineWeight l2 := by
  cases l1 <;> cases l2 <;> simp only [lineSimilar] at h <;> try contradiction
  · rfl
  · subst h; rename_i a _ _ _ _; cases a <;> rfl
  · subst h; rename_i a _ _ _ _ _ _; cases a <;> rfl

/-- Total RISC-V step weight of the execution of `LabSem.evaluate state`. -/
noncomputable def labRvCost {C F : Type} (state : LabSem.State 64 C F) : Nat :=
  if state.clock = 0 then 0
  else match asmFetch state with
    | some (.asm (.asmi (.inst instruction)) _ _) =>
        let next := asmInst instruction state
        if next.failed then 0
        else asmWeight (.inst instruction) + labRvCost (incPc (decClock next))
    | some (.asm (.asmi (.jumpReg register)) _ _) =>
        match state.regs register with
        | .loc sectionId labelId =>
            match locToPc sectionId labelId state.code with
            | none => 0
            | some pc => 1 + labRvCost (updPc pc (decClock state))
        | .word _ => 0
    | some (.asm (.cbw r1 r2) _ _) =>
        match state.regs r1, state.regs r2 with
        | .word address, .word value =>
            match wordSemBufferWrite state.codeBuffer address (value.setWidth 8) with
            | none => 0
            | some buffer => 6 + labRvCost (incPc (decClock { state with codeBuffer := buffer }))
        | _, _ => 0
    | some (.asm (.shareMem operator register address) _ _) =>
        match hshare : shareMemOp operator register address state with
        | none => 0
        | some (.final _, _) => 1
        | some (.ret _ _, next) =>
            have _hnextClock : next.clock = state.clock - 1 :=
              shareMemOp_ret_clock operator register address state next _ _ hshare
            1 + labRvCost { next with
              ioRegs := holShiftSeq 1 next.ioRegs
              ioFpRegs := holShiftSeq 1 next.ioFpRegs }
    | some (.labAsm .halt _ _ _) =>
        match state.regs state.ptrReg with
        | .word _ => 2
        | .loc _ _ => 0
    | some (.labAsm (.locValue register label) _ _ _) =>
        if getPcValue label state = none then 0
        else 2 + labRvCost (incPc (decClock (updReg register (labToLoc label) state)))
    | some (.labAsm (.jump label) _ _ _) =>
        match getPcValue label state with
        | none => 0
        | some pc => 2 + labRvCost (updPc pc (decClock state))
    | some (.labAsm (.jumpCmp comparison register operand label) _ _ _) =>
        match wordSemWordCmp comparison (state.regs register) (regImm operand state) with
        | none => 0
        | some false => 2 + labRvCost (incPc (decClock state))
        | some true =>
            match getPcValue label state with
            | none => 0
            | some pc => 2 + labRvCost (updPc pc (decClock state))
    | some (.labAsm (.call label) _ _ _) =>
        match getPcValue label state with
        | none => 0
        | some pc =>
            match getRetLoc state with
            | none => 0
            | some location =>
                6 + labRvCost (updPc pc (decClock (updReg state.linkReg location state)))
    | some (.labAsm .install _ _ _) =>
        match state.regs state.ptrReg, state.regs state.lenReg, state.regs state.linkReg with
        | .word start, .word finish, .loc sectionId labelId =>
            match wordSemBufferFlush state.codeBuffer start finish,
                locToPc sectionId labelId state.code with
            | some (bytes, buffer), some pc =>
                let (configuration, program) := state.compileOracle 0
                let oracle := holShiftSeq 1 state.compileOracle
                match state.compile configuration program, program with
                | some (compiledBytes, nextConfiguration), ⟨installedSection, _⟩ :: _ =>
                    let valid : Prop := bytes = compiledBytes ∧ (oracle 0).1 = nextConfiguration
                    letI : Decidable valid := Classical.propDecidable _
                    if valid then
                      6 + labRvCost { state with
                        pc := pc
                        codeBuffer := buffer
                        code := state.code ++ program
                        ccRegs := holShiftSeq 1 state.ccRegs
                        ccFpRegs := holShiftSeq 1 state.ccFpRegs
                        regs := fun r => if r = state.ptrReg then .loc installedSection 0
                          else getRegValue (state.ccRegs 0 r) (state.regs r) WordLocW.word
                        fpRegs := fun r => state.ccFpRegs 0 r
                        compileOracle := oracle
                        clock := state.clock - 1 }
                    else 0
                | _, _ => 0
            | _, _ => 0
        | _, _, _ => 0
    | some (.labAsm (.callFFI function) _ _ _) =>
        match state.regs state.lenReg, state.regs state.ptrReg,
            state.regs state.len2Reg, state.regs state.ptr2Reg, state.regs state.linkReg with
        | .word length, .word start, .word length2, .word start2, .loc sectionId labelId =>
            match readBytearrayWordHOL start length.toNat
                    (memLoadByteAuxExact state.memory state.memDomain state.be),
                readBytearrayWordHOL start2 length2.toNat
                    (memLoadByteAuxExact state.memory state.memDomain state.be),
                locToPc sectionId labelId state.code with
            | some configuration, some bytes, some pc =>
                match callFFIHOL state.ffi (.extCall function) configuration bytes with
                | .final _ => 3
                | .ret ffi returned =>
                    3 + labRvCost { state with
                      memory := writeBytearrayExact start2 returned state.memory state.memDomain state.be
                      ffi := ffi
                      ioRegs := holShiftSeq 1 state.ioRegs
                      ioFpRegs := holShiftSeq 1 state.ioFpRegs
                      regs := fun r => getRegValue (state.ioRegs 0 (.extCall function) r)
                        (state.regs r) WordLocW.word
                      fpRegs := fun r => state.ioFpRegs 0 r
                      pc := pc
                      clock := state.clock - 1 }
            | _, _, _ => 0
        | _, _, _, _, _ => 0
    | _ => 0
termination_by state.clock
decreasing_by all_goals (try simp_all [incPc, decClock, updPc, updReg, asmInstConsts]) <;> omega

theorem labRvCost_clock_zero {C F : Type} (s : LabSem.State 64 C F) (h : s.clock = 0) :
    labRvCost s = 0 := by
  rw [labRvCost, if_pos h]

private theorem clockAddSub' {clock extra : Nat} (hne : clock ≠ 0) :
    clock + extra - 1 = clock - 1 + extra := by omega

private theorem asmInst_clock' {C F : Type} (i : HolInst 64) (s : LabSem.State 64 C F) :
    (asmInst i s).clock = s.clock := (asmInstConsts i s).2.2.1

set_option maxHeartbeats 800000 in
/-- Adding extra clock to a non-timeout execution does not change `labRvCost`. -/
theorem labRvCost_addClock {C F : Type} (s : LabSem.State 64 C F) (res : MachineResult)
    (s' : LabSem.State 64 C F) (extra : Nat)
    (hev : evaluate s = (res, s')) (hne : res ≠ .timeOut) :
    labRvCost { s with clock := s.clock + extra } = labRvCost s := by
  have hne' : (evaluate s).1 ≠ .timeOut := by simpa only [hev] using hne
  clear hev hne res s'
  fun_induction evaluate s
  all_goals try contradiction
  all_goals conv_lhs => rw [labRvCost]
  all_goals conv_rhs => rw [labRvCost]
  case case12 st h op reg addr _ _ hf ffi bytes next hs hnextClock ih =>
    have hih := ih hne'
    rw [hnextClock, Nat.add_comm] at hih
    have hc := (shareMemOpAddClockSame st op reg addr extra ffi bytes next
      { name := .sharedMem .mappedRead, configuration := [], bytes := [], outcome := .failed } st).2.1 ⟨h, hs⟩
    rw [Nat.add_comm extra st.clock] at hc
    simp only [asmFetch] at hf
    simp only [Nat.add_eq_zero_iff, h, false_and, ↓reduceIte, asmFetch, hf]
    split <;> split <;> simp_all
  all_goals simp_all +zetaDelta [clockAddSub', asmInst_clock', Nat.add_eq_zero_iff, asmFetch,
    asmInstWithClock, getPcValue, getRetLoc, regImm, incPc, decClock, updPc, updReg]
  case case10 st h op reg addr _ _ _ hs =>
    have hc := (shareMemOpAddClockSame st op reg addr extra st.ffi [] st
      { name := .sharedMem .mappedRead, configuration := [], bytes := [], outcome := .failed } st).1 ⟨h, hs⟩
    rw [Nat.add_comm extra st.clock] at hc
    split <;> split <;> simp_all
  case case11 st h op reg addr _ _ outcome next _ hs =>
    have hc := (shareMemOpAddClockSame st op reg addr extra st.ffi [] st outcome next).2.2 ⟨h, hs⟩
    rw [Nat.add_comm extra st.clock] at hc
    split <;> split <;> simp_all
  case case28 => split <;> simp_all +zetaDelta

set_option maxHeartbeats 600000 in
/-- Domain alignment (`alignDm`) preserves `labRvCost`. -/
theorem labRvCost_alignDM {C F : Type} (hw : goodDimindex 64) (s : LabSem.State 64 C F) :
    labRvCost (alignDm s) = labRvCost s := by
  have hbyteLoad : ∀ (memory : BitVec 64 → WordLocW 64) (domain : BitVec 64 → Bool) (be : Bool),
      memLoadByteAuxExact memory (fun x => domain x && holByteAligned x) be =
        memLoadByteAuxExact memory domain be := by
    intro memory domain be
    funext a
    have ha : holByteAligned (riscvByteAlignHOL a) = true := by
      rw [LabToTarget.riscvByteAlignHOL_eq hw]
      apply (LabToTarget.holAligned_word_iff hw _).2
      rw [holByteAlign_toNat hw]
      exact Nat.mul_mod_left _ _
    simp only [memLoadByteAuxExact, ha, Bool.and_true]
  have hbyteWrite : ∀ (bytes : List (BitVec 8)) (a : BitVec 64)
      (memory : BitVec 64 → WordLocW 64) (domain : BitVec 64 → Bool) (be : Bool),
      writeBytearrayExact a bytes memory (fun x => domain x && holByteAligned x) be =
        writeBytearrayExact a bytes memory domain be := by
    intro bytes a memory domain be
    induction bytes generalizing a memory with
    | nil => rfl
    | cons b bs ih =>
      have ha : holByteAligned (riscvByteAlignHOL a) = true := by
        rw [LabToTarget.riscvByteAlignHOL_eq hw]
        apply (LabToTarget.holAligned_word_iff hw _).2
        rw [holByteAlign_toNat hw]
        exact Nat.mul_mod_left _ _
      simp only [writeBytearrayExact, memStoreByteAuxExact, ha, Bool.and_true, ih]
  have hshared : ∀ (m : HolMemop) (r : Nat) (a : HolAddr 64) (st : LabSem.State 64 C F),
      shareMemOp m r a (alignDm st) =
        (shareMemOp m r a st).map (fun pair => (pair.1, alignDm pair.2)) := by
    intro m r a st
    cases h : shareMemOp m r a st with
    | none =>
      have hn := (shareMemOpAlignDM m r a st st (⟨.sharedMem .mappedRead, [], [], .diverged⟩) st.ffi []).1 h
      simp only [hn, Option.map_none]
    | some pair =>
      rcases pair with ⟨res, next⟩
      cases res with
      | final f => exact (shareMemOpAlignDM m r a st next f st.ffi []).2.1 h
      | ret fs l =>
        exact (shareMemOpAlignDM m r a st next (⟨.sharedMem .mappedRead, [], [], .diverged⟩) fs l).2.2 h
  fun_induction labRvCost s
  case' case10 hc op reg address encoded len hf hs =>
    rename_i st; have hproj := hshared op reg address st
  case' case11 hc op reg address encoded len hf outcome next hs =>
    rename_i st; have hproj := hshared op reg address st
  case' case12 hc op reg address encoded len hf ffi bytes next hs hn ih =>
    rename_i st; have hproj := hshared op reg address st
  all_goals conv_lhs => rw [labRvCost]
  all_goals simp only [asmFetchAlignDM, asmInstAlignDM _ _ hw, getPcValueAlignDM,
    getRetLocAlignDM, regImmAlignDM, alignDmConst,
    decClockAlignDM, incPcAlignDM, updPcAlignDM, updRegAlignDM]
  all_goals try simp only [alignDm]
  all_goals try simp only [hbyteLoad, hbyteWrite]
  all_goals simp_all (config := { zetaDelta := true }) [alignDm, incPc, decClock, updPc, updReg,
    asmInstConsts]
  all_goals repeat' first | rfl | split | simp_all
  all_goals try (split_ifs <;> simp_all)
  all_goals try (set_option backward.dsimp.instances true in dsimp only [alignDm])
  all_goals try rw [if_neg (by tauto)]
  all_goals try (rename_i heq; cases heq.2; exact ih)

/-- Shared-domain alignment (`alignSdm`) preserves `labRvCost`. -/
theorem labRvCost_alignSDM {C F : Type} (hw : goodDimindex 64) (s : LabSem.State 64 C F) :
    labRvCost (alignSdm s) = labRvCost s := by
  have hshared : ∀ (m : HolMemop) (r : Nat) (a : HolAddr 64) (st : LabSem.State 64 C F),
      shareMemOp m r a (alignSdm st) =
        (shareMemOp m r a st).map (fun pair => (pair.1, alignSdm pair.2)) := by
    intro m r a st
    cases h : shareMemOp m r a st with
    | none =>
      have hn := (shareMemOpAlignSDM m r a st st (.ret st.ffi []) hw).1.mp h
      simp only [hn, Option.map_none]
    | some pair => exact (shareMemOpAlignSDM m r a st pair.2 pair.1 hw).2 h
  fun_induction labRvCost s
  case' case10 hc op reg address encoded len hf hs =>
    rename_i st; have hproj := hshared op reg address st
  case' case11 hc op reg address encoded len hf outcome next hs =>
    rename_i st; have hproj := hshared op reg address st
  case' case12 hc op reg address encoded len hf ffi bytes next hs hn ih =>
    rename_i st; have hproj := hshared op reg address st
  all_goals conv_lhs => rw [labRvCost]
  all_goals simp only [asmFetchAlignSDM, asmInstAlignSDM, getPcValueAlignSDM,
    getRetLocAlignSDM, regImmAlignSDM, alignSdmConst,
    decClockAlignSDM, incPcAlignSDM, updPcAlignSDM, updRegAlignSDM]
  all_goals simp_all (config := { zetaDelta := true }) [alignSdm, incPc, decClock, updPc, updReg,
    asmInstConsts]
  all_goals repeat' first | rfl | split | simp_all
  all_goals try (split_ifs <;> simp_all)
  all_goals try (set_option backward.dsimp.instances true in dsimp only [alignSdm])
  all_goals try rw [if_neg (by tauto)]
  all_goals try (rename_i heq; cases heq.2; exact ih)

/-! ## Per-line byte bound `LinesWeightOk` -/

/-- Every target line has encoded byte length at most `4 * lineWeight line`. -/
def LinesWeightOk (code : LabProgHOL 64) : Prop :=
  ∀ sec ∈ code, ∀ line ∈ sec.lines, (lineBytes line).length ≤ 4 * lineWeight line

/-- Boolean checker for one line of `LinesWeightOk`. -/
def lineWeightOkB (line : LabLineHOL 64) : Bool :=
  Nat.ble (lineBytes line).length (4 * lineWeight line)

/-- Boolean checker for one section of `LinesWeightOk`. -/
def secLinesWeightOkB (sec : LabSectionHOL 64) : Bool :=
  sec.lines.all lineWeightOkB

/-- Boolean checker for `LinesWeightOk`, for kernel evaluation on `Final.padded0`. -/
def linesWeightOkB (code : LabProgHOL 64) : Bool :=
  code.all secLinesWeightOkB

theorem linesWeightOkB_nil : linesWeightOkB ([] : LabProgHOL 64) = true := rfl

theorem linesWeightOkB_cons {sec : LabSectionHOL 64} {rest : LabProgHOL 64}
    (hsec : secLinesWeightOkB sec = true) (hrest : linesWeightOkB rest = true) :
    linesWeightOkB (sec :: rest) = true := by
  change (secLinesWeightOkB sec && linesWeightOkB rest) = true
  rw [hsec, hrest]; rfl

theorem linesWeightOkB_append {first rest : LabProgHOL 64}
    (hfirst : linesWeightOkB first = true) (hrest : linesWeightOkB rest = true) :
    linesWeightOkB (first ++ rest) = true := by
  simp only [linesWeightOkB, List.all_append, Bool.and_eq_true] at hfirst hrest ⊢
  exact ⟨hfirst, hrest⟩

theorem linesWeightOk_of_b {code : LabProgHOL 64} (h : linesWeightOkB code = true) :
    LinesWeightOk code := by
  intro sec hsec line hline
  simp only [linesWeightOkB, secLinesWeightOkB, lineWeightOkB, List.all_eq_true] at h
  exact Nat.le_of_ble_eq_true (h sec hsec line hline)

/-- Weighted counterpart of `PosStepBounded`: stepping from `pc` to `pc + 1` in `code2`
advances `posVal` by at most `4 * lineWeight line` whenever `asmFetchAux pc code2 = some line`. -/
def PosStepWeighted (code2 : LabProgHOL 64) : Prop :=
  ∀ pc line, asmFetchAux pc code2 = some line →
    posVal (pc + 1) 0 code2 ≤ posVal pc 0 code2 + 4 * lineWeight line

theorem posStepWeighted_aux (code : LabProgHOL 64) :
    (∀ sec ∈ code, secLabelZero sec) → LinesWeightOk code →
    ∀ i pos line, asmFetchAux i code = some line →
      posVal (i + 1) pos code ≤ posVal i pos code + 4 * lineWeight line := by
  induction code with
  | nil => intro _ _ i pos line hf; simp [asmFetchAux] at hf
  | cons sec code ih =>
    rcases sec with ⟨k, lines⟩
    intro h hL
    have htail : ∀ sec ∈ code, secLabelZero sec := fun sec hm => h sec (by simp [hm])
    have hLtail : LinesWeightOk code := fun sec hm => hL sec (by simp [hm])
    have hlines : ∀ line ∈ lines, labelZero line := h ⟨k, lines⟩ (by simp)
    have hLlines : ∀ line ∈ lines, (lineBytes line).length ≤ 4 * lineWeight line :=
      hL ⟨k, lines⟩ (by simp)
    clear h hL
    induction lines with
    | nil =>
      intro i pos line hf
      simp only [posVal, asmFetchAux] at hf ⊢
      exact ih htail hLtail i pos line hf
    | cons l lines ihLines =>
      have hhead := hlines l (by simp)
      have hLhead := hLlines l (by simp)
      have ht : ∀ line ∈ lines, labelZero line := fun line hm => hlines line (by simp [hm])
      have hLt : ∀ line ∈ lines, (lineBytes line).length ≤ 4 * lineWeight line :=
        fun line hm => hLlines line (by simp [hm])
      have hzero : ∀ pos, posVal 0 pos (⟨k, lines⟩ :: code) = pos := fun pos =>
        secLabelZero_posVal_zero _ pos (by
          intro sec hm
          rcases List.mem_cons.mp hm with rfl | hm
          · exact ht
          · exact htail sec hm)
      intro i pos line hf
      cases l with
      | label sid lid n =>
        simp only [labelZero] at hhead
        subst n
        simp only [asmFetchAux, isLabelHOL, ↓reduceIte] at hf
        simp only [posVal, isLabelHOL, ↓reduceIte, lineLength, Nat.add_zero]
        exact ihLines ht hLt i pos line hf
      | asm b bytes len =>
        simp only [lineBytes] at hLhead
        simp only [asmFetchAux, isLabelHOL, Bool.false_eq_true, ↓reduceIte] at hf
        simp only [posVal, isLabelHOL, Bool.false_eq_true, ↓reduceIte, lineLength,
          Nat.add_one_ne_zero, Nat.add_sub_cancel]
        by_cases hi : i = 0
        · subst hi
          simp only [↓reduceIte, Option.some.injEq] at hf
          subst hf
          simp only [↓reduceIte, hzero]
          omega
        · simp only [hi, ↓reduceIte] at hf ⊢
          have := ihLines ht hLt (i - 1) (pos + bytes.length) line hf
          rwa [show i - 1 + 1 = i by omega] at this
      | labAsm a w bytes len =>
        simp only [lineBytes] at hLhead
        simp only [asmFetchAux, isLabelHOL, Bool.false_eq_true, ↓reduceIte] at hf
        simp only [posVal, isLabelHOL, Bool.false_eq_true, ↓reduceIte, lineLength,
          Nat.add_one_ne_zero, Nat.add_sub_cancel]
        by_cases hi : i = 0
        · subst hi
          simp only [↓reduceIte, Option.some.injEq] at hf
          subst hf
          simp only [↓reduceIte, hzero]
          omega
        · simp only [hi, ↓reduceIte] at hf ⊢
          have := ihLines ht hLt (i - 1) (pos + bytes.length) line hf
          rwa [show i - 1 + 1 = i by omega] at this

theorem posStepWeighted_of_linesWeightOk (code2 : LabProgHOL 64) (c : AsmConfigExact 64)
    (labs : Spt (Spt Nat)) (ffis : List HolFfiName) (n : Nat)
    (henc : allEncOk c labs ffis n code2) (hL : LinesWeightOk code2) :
    PosStepWeighted code2 := fun pc line hf =>
  posStepWeighted_aux code2 (allEncOk_implies_secLabelZero c labs ffis n code2 henc) hL pc 0 line hf

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.labRvCost_addClock
#print axioms InitECandidate.Solver.RvBound.labRvCost_alignDM
#print axioms InitECandidate.Solver.RvBound.labRvCost_alignSDM
#print axioms InitECandidate.Solver.RvBound.posStepWeighted_of_linesWeightOk
