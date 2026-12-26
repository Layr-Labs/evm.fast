import InitECandidate.Solver.PanDirect.StmtComp

/-!
# Soundness of ROM Constant-Store Chain Compilation (`ConstPoolProof.lean`)

Proves `exec_constStoreChain`: a matched contiguous chain of `≥ 64` word stores
`st g + 0, c_0; st g + 8, c_1; ...` executes identically to Pancake semantics via
`compileConstStoreChain` (loading from the ROM constant pool at `constPoolPc + poolOff`)
in `constStoreChainSteps poolOff ws.length` RISC-V steps.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## 1. Static property preservation across `peelConstStores` -/

theorem peelConstStores_countFrameWords (ns : Nat) (g : MlS) (off : Nat) (p : ProgHOL 64) :
    countFrameWords ns (peelConstStores g off p).2 ≤ countFrameWords ns p := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · have ih := peelConstStores_countFrameWords ns g (off + 8) rest
      simp only [countFrameWords]
      omega
    · exact Nat.le_refl _
  · exact Nat.le_refl _

theorem peelConstStores_stmtStackOk (L : ProgLayout) (budget : MlS → Nat) (env : LocalEnv) (rem : Nat)
    (g : MlS) (off : Nat) (p : ProgHOL 64)
    (h : stmtStackOk L budget env rem p = true) :
    stmtStackOk L budget env rem (peelConstStores g off p).2 = true := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · simp only [stmtStackOk, Bool.and_eq_true] at h
      exact peelConstStores_stmtStackOk L budget env rem g (off + 8) rest h.2
    · exact h
  · exact h

theorem peelConstStores_stmtMaxWhileTickSteps (L : ProgLayout) (env : LocalEnv) (ns : Nat)
    (g : MlS) (off : Nat) (p : ProgHOL 64) :
    stmtMaxWhileTickSteps L env ns (peelConstStores g off p).2 ≤ stmtMaxWhileTickSteps L env ns p := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · have ih := peelConstStores_stmtMaxWhileTickSteps L env ns g (off + 8) rest
      simp only [stmtMaxWhileTickSteps]
      omega
    · exact Nat.le_refl _
  · exact Nat.le_refl _

/-! ## 2. ROM Constant Pool Extraction (`ConstChainsPacked`) -/

def ConstChainsPacked (baseOff : Nat) : List (MlS × Nat × List (BitVec 64)) → Prop
  | [] => True
  | (_, off, ws) :: rest =>
      off = baseOff ∧ ConstChainsPacked (baseOff + 8 * ws.length) rest

theorem packConstChains_packed (seen : List MlS) (off : Nat) (raw : List (MlS × List (BitVec 64))) :
    ConstChainsPacked off (packConstChains seen off raw) := by
  induction raw generalizing seen off with
  | nil => trivial
  | cons hd rest ih =>
    rcases hd with ⟨g, ws⟩
    simp only [packConstChains]
    split_ifs
    · exact ih seen off
    · exact ⟨rfl, ih (g :: seen) (off + 8 * ws.length)⟩

theorem buildLayout_constChains_packed (decls : List (DeclHOL 64)) :
    ConstChainsPacked 0 (buildLayout decls).constChains :=
  packConstChains_packed [] 0 _

private theorem flatMap_wordToBytes64_length (ws : List (BitVec 64)) :
    (ws.flatMap wordToBytes64).length = 8 * ws.length := by
  induction ws with
  | nil => rfl
  | cons w rest ih =>
    simp only [List.flatMap_cons, List.length_append, List.length_cons, ih]
    change 8 + 8 * rest.length = 8 * (rest.length + 1)
    omega

theorem constPool_slice_of_mem {cs : List (MlS × Nat × List (BitVec 64))} {baseOff : Nat}
    {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    (hpack : ConstChainsPacked baseOff cs)
    (hload : bytesInMemoryHOL (BitVec.ofNat 64 (constPoolPc + baseOff)) (constChainsBytes cs) mem dom)
    {g : MlS} {off : Nat} {ws : List (BitVec 64)} (hmem : (g, off, ws) ∈ cs) :
    bytesInMemoryHOL (BitVec.ofNat 64 (constPoolPc + off)) (ws.flatMap wordToBytes64) mem dom := by
  induction cs generalizing baseOff with
  | nil => cases hmem
  | cons hd rest ih =>
    rcases hd with ⟨g0, off0, ws0⟩
    rcases hpack with ⟨rfl, hpackRest⟩
    simp only [constChainsBytes, bytesInMemory_append, flatMap_wordToBytes64_length,
      ← BitVec.ofNat_add, Nat.add_assoc] at hload
    simp only [List.mem_cons, Prod.mk.injEq] at hmem
    rcases hmem with ⟨_, rfl, rfl⟩ | hrest
    · exact hload.1
    · exact ih hpackRest hload.2 hrest

private theorem wordStoredAt_of_bytesInMemory_wordToBytes64
    {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop} {a w : BitVec 64}
    (h : bytesInMemoryHOL a (wordToBytes64 w) mem dom) :
    wordStoredAt mem a w ∧ ∀ i : Nat, i < 8 → dom (a + BitVec.ofNat 64 i) := by
  simp only [wordToBytes64, bytesInMemoryHOL] at h
  rcases h with ⟨h0, d0, h1, d1, h2, d2, h3, d3, h4, d4, h5, d5, h6, d6, h7, d7, _⟩
  have hnorm : ∀ (n : Nat), a + 1 + 1 = a + BitVec.ofNat 64 2 := fun _ => by bv_omega
  refine ⟨fun i hi => ?_, fun i hi => ?_⟩
  · have h8 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 := by omega
    rcases h8 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    · simpa using h0
    · simpa using h1
    · simpa [show a + BitVec.ofNat 64 2 = a + 1 + 1 by bv_omega] using h2
    · simpa [show a + BitVec.ofNat 64 3 = a + 1 + 1 + 1 by bv_omega] using h3
    · simpa [show a + BitVec.ofNat 64 4 = a + 1 + 1 + 1 + 1 by bv_omega] using h4
    · simpa [show a + BitVec.ofNat 64 5 = a + 1 + 1 + 1 + 1 + 1 by bv_omega] using h5
    · simpa [show a + BitVec.ofNat 64 6 = a + 1 + 1 + 1 + 1 + 1 + 1 by bv_omega] using h6
    · simpa [show a + BitVec.ofNat 64 7 = a + 1 + 1 + 1 + 1 + 1 + 1 + 1 by bv_omega] using h7
  · have h8 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 := by omega
    rcases h8 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    · simpa using d0
    · simpa using d1
    · simpa [show a + BitVec.ofNat 64 2 = a + 1 + 1 by bv_omega] using d2
    · simpa [show a + BitVec.ofNat 64 3 = a + 1 + 1 + 1 by bv_omega] using d3
    · simpa [show a + BitVec.ofNat 64 4 = a + 1 + 1 + 1 + 1 by bv_omega] using d4
    · simpa [show a + BitVec.ofNat 64 5 = a + 1 + 1 + 1 + 1 + 1 by bv_omega] using d5
    · simpa [show a + BitVec.ofNat 64 6 = a + 1 + 1 + 1 + 1 + 1 + 1 by bv_omega] using d6
    · simpa [show a + BitVec.ofNat 64 7 = a + 1 + 1 + 1 + 1 + 1 + 1 + 1 by bv_omega] using d7

theorem wordsLoaded_of_bytesInMemory {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {addr : Nat} {ws : List (BitVec 64)}
    (h : bytesInMemoryHOL (BitVec.ofNat 64 addr) (ws.flatMap wordToBytes64) mem dom) :
    ∀ (j : Nat) (hj : j < ws.length),
      wordStoredAt mem (BitVec.ofNat 64 (addr + 8 * j)) ws[j] ∧
      ∀ b : Nat, b < 8 → dom (BitVec.ofNat 64 (addr + 8 * j) + BitVec.ofNat 64 b) := by
  induction ws generalizing addr with
  | nil => intro j hj; simp at hj
  | cons w rest ih =>
    simp only [List.flatMap_cons, bytesInMemory_append] at h
    have hlen8 : (wordToBytes64 w).length = 8 := rfl
    rw [hlen8, ← BitVec.ofNat_add] at h
    intro j hj
    cases j with
    | zero =>
      simpa only [Nat.mul_zero, Nat.add_zero, List.getElem_cons_zero] using
        wordStoredAt_of_bytesInMemory_wordToBytes64 h.1
    | succ k =>
      have hk := ih h.2 k (by simp at hj; omega)
      simpa only [show addr + 8 + 8 * k = addr + 8 * (k + 1) by omega, List.getElem_cons_succ] using hk

theorem constPool_words_of_lookup {decls : List (DeclHOL 64)}
    {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    (hpool : ConstPoolLoaded (buildLayout decls).constChains mem dom)
    {g : MlS} {ws : List (BitVec 64)} {poolOff : Nat}
    (hlu : (buildLayout decls).lookupConstChain g ws = some poolOff) :
    poolOff % 8 = 0 ∧
    ∀ (j : Nat) (hj : j < ws.length),
      wordStoredAt mem (BitVec.ofNat 64 (constPoolPc + poolOff + 8 * j)) ws[j] ∧
      ∀ b : Nat, b < 8 → dom (BitVec.ofNat 64 (constPoolPc + poolOff + 8 * j) + BitVec.ofNat 64 b) := by
  unfold ProgLayout.lookupConstChain at hlu
  cases hf : (buildLayout decls).constChains.find? (fun e => e.1 == g) with
  | none => simp [hf] at hlu
  | some e =>
    rcases e with ⟨g0, off0, ws0⟩
    simp only [hf] at hlu
    split_ifs at hlu with hws
    simp only [Option.some.injEq] at hlu
    subst hlu
    have hwsEq : ws0 = ws := beq_iff_eq.mp hws
    subst hwsEq
    have hmem : (g0, off0, ws0) ∈ (buildLayout decls).constChains := List.mem_of_find?_eq_some hf
    have hpack := buildLayout_constChains_packed decls
    have hmod8 : ∀ (cs : List (MlS × Nat × List (BitVec 64))) (b : Nat),
        b % 8 = 0 → ConstChainsPacked b cs → (g0, off0, ws0) ∈ cs → off0 % 8 = 0 := by
      intro cs b hb hp hm
      induction cs generalizing b with
      | nil => cases hm
      | cons c rest ih =>
        rcases c with ⟨_, _, wsc⟩
        rcases hp with ⟨hbEq, hp'⟩
        simp only [List.mem_cons, Prod.mk.injEq] at hm
        rcases hm with ⟨_, rfl, _⟩ | hr
        · omega
        · exact ih (b + 8 * wsc.length) (by omega) hp' hr
    have hslice := constPool_slice_of_mem hpack (by unfold ConstPoolLoaded at hpool; simpa only [Nat.add_zero] using hpool) hmem
    exact ⟨hmod8 _ 0 rfl hpack hmem, wordsLoaded_of_bytesInMemory hslice⟩

/-! ## 3. Pancake semantics of `peelConstStores` -/

def applyConstStores {σ : Type} [DecidablePred (ordinaryDomain)]
    (base : BitVec 64) (off : Nat) : List (BitVec 64) →
    PanSemStateFiniteExact 64 σ → Option (PanSemStateFiniteExact 64 σ)
  | [], st => some st
  | w :: rest, st =>
      match panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain st.memory with
      | none => none
      | some m' => applyConstStores base (off + 8) rest { st with memory := m' }

theorem applyConstStores_append {σ : Type} [DecidablePred (ordinaryDomain)]
    (base : BitVec 64) (off : Nat) (ws1 ws2 : List (BitVec 64))
    (st st2 : PanSemStateFiniteExact 64 σ)
    (h : applyConstStores base off (ws1 ++ ws2) st = some st2) :
    ∃ st1, applyConstStores base off ws1 st = some st1 ∧
      applyConstStores base (off + 8 * ws1.length) ws2 st1 = some st2 := by
  induction ws1 generalizing off st with
  | nil => exact ⟨st, rfl, by simpa using h⟩
  | cons w rest ih =>
    simp only [List.cons_append, applyConstStores] at h ⊢
    cases hst : panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain st.memory with
    | none => simp [hst] at h
    | some m' =>
      simp only [hst] at h
      obtain ⟨st1, h1, h2⟩ := ih (off + 8) { st with memory := m' } h
      exact ⟨st1, h1, by simpa only [List.length_cons, show off + 8 + 8 * rest.length = off + 8 * (rest.length + 1) by omega] using h2⟩

theorem applyConstStores_preserves_fields {σ : Type} [DecidablePred (ordinaryDomain)]
    {base : BitVec 64} {off : Nat} {ws : List (BitVec 64)}
    {st st' : PanSemStateFiniteExact 64 σ}
    (h : applyConstStores base off ws st = some st') :
    st'.clock = st.clock ∧ st'.locals = st.locals ∧ st'.globals = st.globals ∧
    st'.code = st.code ∧ st'.eshapes = st.eshapes ∧ st'.structs = st.structs ∧
    st'.memaddrs = st.memaddrs ∧ st'.shMemaddrs = st.shMemaddrs ∧
    st'.be = st.be ∧ st'.baseAddr = st.baseAddr ∧ st'.topAddr = st.topAddr ∧
    st'.ffi = st.ffi := by
  induction ws generalizing off st with
  | nil => simp only [applyConstStores, Option.some.injEq] at h; subst h; exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩
  | cons w rest ih =>
    simp only [applyConstStores] at h
    cases hst : panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain st.memory with
    | none => simp [hst] at h
    | some m' =>
      simp only [hst] at h
      simpa using ih h

private theorem applyConstStores_shift {σ : Type} [DecidablePred (ordinaryDomain)]
    (dstBase : BitVec 64) (d : Nat) (xs : List (BitVec 64)) (off : Nat)
    (stx : PanSemStateFiniteExact 64 σ) :
    applyConstStores dstBase (d + off) xs stx =
      applyConstStores (dstBase + BitVec.ofNat 64 d) off xs stx := by
  induction xs generalizing off stx with
  | nil => rfl
  | cons x xrest ihx =>
    simp only [applyConstStores]
    have haddr : dstBase + BitVec.ofNat 64 (d + off) =
        (dstBase + BitVec.ofNat 64 d) + BitVec.ofNat 64 off := by
      rw [BitVec.ofNat_add]; bv_omega
    rw [haddr]
    cases panMemStoresHOL (dstBase + BitVec.ofNat 64 d + BitVec.ofNat 64 off) [.word x] ordinaryDomain stx.memory with
    | none => rfl
    | some mx =>
      simpa only [show d + off + 8 = d + (off + 8) by omega] using ihx (off + 8) { stx with memory := mx }

theorem eval_one_const_store {σ : Type} [DecidablePred (ordinaryDomain)]
    (panSt : PanSemStateFiniteExact 64 σ) (g : MlS) (off : Nat) (base w : BitVec 64)
    (hdom : panSt.memaddrs = ordinaryDomain)
    (hg : panSt.globals.lookup g = some (.val (.word base))) :
    evaluateHOLFiniteState panSt
      (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w)) =
    match panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain panSt.memory with
    | none => (some .error, panSt)
    | some m' => (none, { panSt with memory := m' }) := by
  letI : DecidablePred panSt.memaddrs := fun a => Classical.propDecidable (panSt.memaddrs a)
  letI : DecidablePred panSt.shMemaddrs := fun a => Classical.propDecidable (panSt.shMemaddrs a)
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  have hevA : evalHOLExact panSt.toExact (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) =
      some (.val (.word (base + BitVec.ofNat 64 off))) := by
    simp only [evalHOLExact, evalListHOLExact, hg, Option.map,
      List.all_cons, List.all_nil, Bool.and_true, valueIsWord, ↓reduceIte,
      wordOpHOL, wordOp, List.map_cons, List.map_nil, valueWord,
      List.foldr_cons, List.foldr_nil]
    rw [add_zero]
  have hevV : evalHOLExact panSt.toExact (.const w) = some (.val (.word w)) := rfl
  simp only [hevA, hevV, flattenHOL]
  have hms : @panMemStoresHOL 64 _ (base + BitVec.ofNat 64 off) [HolWordLab.word w] panSt.memaddrs _ panSt.memory =
      @panMemStoresHOL 64 _ (base + BitVec.ofNat 64 off) [HolWordLab.word w] ordinaryDomain _ panSt.memory := by
    have hgen : ∀ (P : BitVec 64 → Prop) (hP : panSt.memaddrs = P)
        (d1 : DecidablePred panSt.memaddrs) (d2 : DecidablePred P),
        @panMemStoresHOL 64 _ (base + BitVec.ofNat 64 off) [HolWordLab.word w] panSt.memaddrs d1 panSt.memory =
        @panMemStoresHOL 64 _ (base + BitVec.ofNat 64 off) [HolWordLab.word w] P d2 panSt.memory := by
      intro P hP d1 d2; subst hP; congr 1
    exact hgen ordinaryDomain hdom _ _
  rw [hms]
  cases panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain panSt.memory <;> rfl

theorem peelConstStores_eval {σ : Type} [DecidablePred (ordinaryDomain)]
    (panSt : PanSemStateFiniteExact 64 σ) (g : MlS) (off : Nat) (base : BitVec 64)
    (p : ProgHOL 64) (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ)
    (hdom : panSt.memaddrs = ordinaryDomain)
    (hg : panSt.globals.lookup g = some (.val (.word base)))
    (heval : evaluateHOLFiniteState panSt p = (res, panSt'))
    (hnoErr : res ≠ some .error) :
    ∃ panStMid,
      applyConstStores base off (peelConstStores g off p).1 panSt = some panStMid ∧
      evaluateHOLFiniteState panStMid (peelConstStores g off p).2 = (res, panSt') := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs with hcond
    · simp only [Bool.and_eq_true, beq_iff_eq] at hcond
      obtain ⟨rfl, rfl⟩ := hcond
      rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
      dsimp only at heval
      rw [eval_one_const_store panSt g' off base w hdom hg] at heval
      cases hst : panMemStoresHOL (base + BitVec.ofNat 64 off) [.word w] ordinaryDomain panSt.memory with
      | none =>
        simp only [hst, Prod.mk.injEq] at heval
        exact absurd heval.1.symm hnoErr
      | some m' =>
        simp only [hst] at heval
        obtain ⟨mid, hmid, htail⟩ :=
          peelConstStores_eval { panSt with memory := m' } g' (off + 8) base rest res panSt'
            hdom hg heval hnoErr
        refine ⟨mid, ?_, htail⟩
        simp only [applyConstStores, hst]
        exact hmid
    · exact ⟨panSt, rfl, heval⟩
  · exact ⟨panSt, rfl, heval⟩

/-! ## 4. Executing `compileConstStoreChain` on `AsmState 64` -/

private theorem exec_constCopy_one {σ : Type} [DecidablePred (ordinaryDomain)]
    (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw : Nat) (savedFp savedRa : BitVec 64)
    (pc j : Nat) (hj : j < 255) (srcBase dstBase w : BitVec 64)
    (panSt panSt1 : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hr2 : st.regs R_T2 = srcBase) (hr1 : st.regs R_T1 = dstBase)
    (hsrcAlign : (srcBase + BitVec.ofNat 64 (8 * j)).toNat % 8 = 0)
    (hsrcDom : ∀ b : Nat, b < 8 → st.memDomain (srcBase + BitVec.ofNat 64 (8 * j) + BitVec.ofNat 64 b))
    (hsrcWord : wordStoredAt st.mem (srcBase + BitVec.ofNat 64 (8 * j)) w)
    (hcode : CodeAt st.mem st.memDomain pc
      [ .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * j)))),
        .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * j)))) ])
    (hrange : PcExecRange pc 8)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpan : panMemStoresHOL (dstBase + BitVec.ofNat 64 (8 * j)) [.word w] ordinaryDomain panSt.memory = some panSt1.memory)
    (hpanEq : panSt1 = { panSt with memory := panSt1.memory }) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi 2 st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panSt1 st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 8) ∧
      st'.regs R_T2 = srcBase ∧ st'.regs R_T1 = dstBase ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem ∧
      (∀ a : BitVec 64, a.toNat < sourceBase → st'.mem a = st.mem a) := by
  have hoffOk : asmAddrOffsetOkExact riscvConfig (BitVec.ofNat 64 (8 * j)) = true := by
    simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
    have hto : (BitVec.ofNat 64 (8 * j)).toInt = (8 * j : Int) := bv64_toInt_ofNat_of_lt (by omega)
    have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
    have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
    exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩
  obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcode
  have hb1 : instBytes (.inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * j))))) = 4 := by
    rw [instBytes_eq_four_mul]; rfl
  rw [hb1] at hc2
  -- Step 1: `ld R_T0, (8*j)(R_T2)`
  have hrun1 := exec_load64 decls K st panSt.ffi pc R_T0 R_T2 (BitVec.ofNat 64 (8 * j)) w
    hrel.okBase hpc (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    (by decide) (by decide) hoffOk (by rwa [hr2]) (by rwa [hr2]) (by rwa [hr2])
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_T0 w st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩
  -- Unpack `panMemStoresHOL` for `dstAddr`
  set dstAddr := dstBase + BitVec.ofNat 64 (8 * j)
  have hdstOrd : ordinaryDomain dstAddr ∧
      panSt1.memory = fun a => if a = dstAddr then .word w else panSt.memory a := by
    simp only [panMemStoresHOL, panMemStoreHOL] at hpan
    split_ifs at hpan with ho
    simp only [Option.some.injEq] at hpan
    exact ⟨ho, hpan.symm⟩
  obtain ⟨hdstAlign, hdstLo, hdstHi⟩ := ordinaryDomain_iff dstAddr |>.mp hdstOrd.1
  have hheapEnd8 : heapEnd % 8 = 0 := by decide
  have hdstHi8 : dstAddr.toNat + 8 ≤ heapEnd := by omega
  have hdstDom : ∀ b : Nat, b < 8 → st1.memDomain (dstAddr + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok1.memDomain_eq]
    apply ordinaryByte_in_programDomain _ hadm
    unfold inOrdinaryBytes
    have hlt64 : dstAddr.toNat + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hdstHi; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt hlt64]
    omega
  -- Step 2: `sd R_T0, (8*j)(R_T1)`
  have hst1r1 : st1.regs R_T1 = dstBase := by
    dsimp only [st1, updPc, updReg]; rw [if_neg (by decide)]; exact hr1
  have hst1r0 : st1.regs R_T0 = w := by dsimp only [st1, updPc, updReg]; simp
  have hrun2 := exec_store64 decls K st1 panSt.ffi (pc + 4) R_T0 R_T1 (BitVec.ofNat 64 (8 * j))
    hok1 rfl hc2 (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hoffOk (by rw [hst1r1]; exact hdstAlign) (by rw [hst1r1]; exact hdstDom)
  let st2 := updPc (BitVec.ofNat 64 (pc + 4 + 4))
    { st1 with mem := memWriteWord64 st.mem dstAddr w }
  have hst2Eq : updPc (BitVec.ofNat 64 (pc + 4 + 4))
      { st1 with mem := memWriteWord64 st1.mem (st1.regs R_T1 + BitVec.ofNat 64 (8 * j)) (st1.regs R_T0) } = st2 := by
    simp only [st2, hst1r1, hst1r0]; rfl
  rw [hst2Eq] at hrun2
  have hlt64 : dstAddr.toNat + 8 < 2 ^ 64 := by
    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hdstHi; omega
  have hramPres : ∀ x : BitVec 64, x.toNat < sourceBase → st2.mem x = st.mem x := fun x hx =>
    memWriteWord64_preserves_lt (lo := sourceBase) hdstLo hlt64 hx
  have hgeHeapPres : ∀ x : BitVec 64, heapEnd ≤ x.toNat → st2.mem x = st.mem x := fun x hx =>
    memWriteWord64_preserves_ge (hi := heapEnd) hdstHi8 hx
  have hcode2 : ProgramCodeLoaded decls st2.mem st2.memDomain :=
    programCodeLoaded_preserved_by_ram_write hadm hrel.codeLoaded hramPres
  have hord2 : OrdinaryMemRel panSt1.memory st2.mem := by
    intro a ha
    rw [hdstOrd.2]
    by_cases heq : a = dstAddr
    · subst heq; simp only [↓reduceIte]; exact wordStoredAt_memWriteWord64 st.mem dstAddr w
    · simp only [heq, ↓reduceIte]
      have hoA := hrel.ordMem a ha
      cases hpm : panSt.memory a with
      | word wa =>
        rw [hpm] at hoA
        apply wordStoredAt_congr hoA
        intro b hb
        apply memWriteWord64_other
        intro b' hb' hbeq
        have ⟨haAlign, haLo, haHi⟩ := ordinaryDomain_iff a |>.mp ha
        have ha64 : a.toNat + b < 2 ^ 64 := by
          simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at haHi; omega
        have hd64 : dstAddr.toNat + b' < 2 ^ 64 := by omega
        have hnat : a.toNat + b = dstAddr.toNat + b' := by
          have := congrArg BitVec.toNat hbeq
          rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : b' < 2 ^ 64),
            Nat.mod_eq_of_lt ha64, Nat.mod_eq_of_lt hd64] at this
          exact this
        exact heq (BitVec.eq_of_toNat_eq (by omega))
  have hglobs2 : GlobalsRel L panSt1.globals st2.mem := by
    have hglEq : panSt1.globals = panSt.globals := by rw [hpanEq]
    rw [hglEq]
    refine ⟨hrel.globs.1, hrel.globs.2.1, fun i g hg => ?_⟩
    obtain ⟨wg, hlu, hws⟩ := hrel.globs.2.2 i g hg
    refine ⟨wg, hlu, wordStoredAt_congr hws fun b hb => ?_⟩
    apply hgeHeapPres
    have hi : i < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hg).1 hrel.globs.1
    have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega
  have hloc2 : LocalEnvRel env (st2.regs R_FP) fw aw panSt1.locals st2.mem := by
    have hlocEq : panSt1.locals = panSt.locals := by rw [hpanEq]
    have hfp2 : st2.regs R_FP = st.regs R_FP := by
      dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]
    rw [hlocEq, hfp2]
    refine ⟨hrel.locals.1, hrel.locals.2.1, fun x slot hlu => ?_⟩
    obtain ⟨v, hvl, hvsh, hvws⟩ := hrel.locals.2.2 x slot hlu
    have hmemSlot : slot ∈ env := List.mem_of_find?_eq_some hlu
    have hsir := hrel.locals.1 slot hmemSlot
    refine ⟨v, hvl, hvsh, wordsStoredDown_congr hvws fun k hk b hb => ?_⟩
    apply hgeHeapPres
    have hkw : k < shapeWords slot.shape := by
      rw [flattenWords_length_eq_shapeWords v (by rw [hvsh]; exact hsir.1), hvsh] at hk; exact hk
    have haddr := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsir k hkw
    have hleH := heapEnd_le_stackStart
    have h64 : (st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset - 8 * (k : Int))).toNat + b < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at haddr; omega
    have haddrEq : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * k)) =
        st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset - 8 * (k : Int)) := by
      have hsub : BitVec.ofInt 64 (slot.fpOffset - 8 * (k : Int)) =
          BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * k) := by
        rw [Int.sub_eq_add_neg, BitVec.ofInt_add, BitVec.ofInt_neg, ← BitVec.sub_eq_add_neg,
          show (8 * (k : Int)) = ((8 * k : Nat) : Int) by push_cast; rfl, BitVec.ofInt_natCast]
      rw [hsub]; bv_omega
    rw [haddrEq, BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt h64]
    omega
  have hfp2 : st2.regs R_FP = st.regs R_FP := by
    dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]
  have hleH := heapEnd_le_stackStart
  have hfpGeS := hrel.fpBounds.1
  have hfpLeR := hrel.fpBounds.2
  have hwsFp2 : wordStoredAt st2.mem (st.regs R_FP) savedFp := by
    apply wordStoredAt_congr hwsFp fun b hb => hgeHeapPres _ ?_
    have h64 : (st.regs R_FP).toNat + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  have hwsRa2 : wordStoredAt st2.mem (st.regs R_FP + 8) savedRa := by
    apply wordStoredAt_congr hwsRa fun b hb => hgeHeapPres _ ?_
    have h64 : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat,
      show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : (st.regs R_FP).toNat + 8 < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  refine ⟨st2, AsmRun.trans hrun1 hrun2,
    ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
      hcode2,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]; exact hrel.regBase,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]; exact hrel.regGp,
      by rw [hfp2]; exact hrel.fpAligned, by rw [hfp2]; exact hrel.fpBounds,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hrel.spEq,
      hord2, hglobs2, hloc2, by rw [hpanEq]; exact hrel.declsOk⟩,
    by simp [st2, updPc, Nat.add_assoc],
    by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]; exact hr2,
    by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide)]; exact hr1,
    hfp2, hwsFp2, hwsRa2,
    fun a ha => hgeHeapPres a (by omega),
    fun s hs _ k hk b hb => hgeHeapPres _ ?_,
    hramPres⟩
  have haddr := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds (hrel.locals.1 s hs) k hk
  have h64 : (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (k : Int))).toNat + b < 2 ^ 64 := by
    simp only [ramEnd, ramStart, ramSize] at haddr; omega
  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
    Nat.mod_eq_of_lt h64]; omega

private theorem exec_constCopyChunk {σ : Type} [DecidablePred (ordinaryDomain)]
    (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw : Nat) (savedFp savedRa : BitVec 64)
    (pc : Nat) (srcAddr : Nat) (dstBase : BitVec 64) (ws : List (BitVec 64))
    (hwsLe : ws.length ≤ 255)
    (hsrc8 : srcAddr % 8 = 0) (hsrcHi : srcAddr + 8 * ws.length < sourceBase)
    (panSt panSt1 : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hr2 : st.regs R_T2 = BitVec.ofNat 64 srcAddr) (hr1 : st.regs R_T1 = dstBase)
    (hsrcWords : ∀ (j : Nat) (hj : j < ws.length),
      wordStoredAt st.mem (BitVec.ofNat 64 (srcAddr + 8 * j)) ws[j] ∧
      ∀ b : Nat, b < 8 → st.memDomain (BitVec.ofNat 64 (srcAddr + 8 * j) + BitVec.ofNat 64 b))
    (hcode : CodeAt st.mem st.memDomain pc (emitConstCopyChunk ws.length))
    (hrange : PcExecRange pc (8 * ws.length))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpan : applyConstStores dstBase 0 ws panSt = some panSt1) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi (2 * ws.length) st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panSt1 st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 8 * ws.length) ∧
      st'.regs R_T2 = BitVec.ofNat 64 srcAddr ∧ st'.regs R_T1 = dstBase ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem ∧
      (∀ a : BitVec 64, a.toNat < sourceBase → st'.mem a = st.mem a) := by
  induction ws using List.reverseRecOn generalizing panSt1 with
  | nil =>
    simp only [applyConstStores, Option.some.injEq] at hpan; subst hpan
    exact ⟨st, AsmRun.refl _ _ _, hrel, by simpa using hpc, hr2, hr1, rfl,
      hwsFp, hwsRa, callerStackPreserved_refl _ _ _, shadowedMemPreserved_refl _ _ _, fun _ _ => rfl⟩
  | append_singleton pref w ih =>
    simp only [List.length_append, List.length_singleton] at hwsLe hsrcHi hrange hcode ⊢
    obtain ⟨panMid, hpanPref, hpanLast⟩ := applyConstStores_append dstBase 0 pref [w] panSt panSt1 hpan
    have hchunkSplit : emitConstCopyChunk (pref.length + 1) =
        emitConstCopyChunk pref.length ++
        [ .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * pref.length)))),
          .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * pref.length)))) ] := by
      unfold emitConstCopyChunk
      rw [List.range_succ, List.flatMap_append]
      simp
    rw [hchunkSplit, codeAt_append] at hcode
    have hprefB : progBytesLen (emitConstCopyChunk pref.length) = 8 * pref.length := by
      rw [progBytesLen_eq_four_mul_steps, emitConstCopyChunk_steps]; omega
    rw [hprefB] at hcode
    obtain ⟨stM, hrunM, hrelM, hpcM, hr2M, hr1M, hfpM, hwsFpM, hwsRaM, hcsM, hshM, hramM⟩ :=
      ih (by omega) (by omega) panMid
        (fun j hj => by
          have := hsrcWords j (by simp; omega)
          simpa [List.getElem_append_left hj] using this)
        hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hpanPref
    have hdomEq : stM.memDomain = st.memDomain := by
      rw [hrelM.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
    have hcodeLast : CodeAt stM.mem stM.memDomain (pc + 8 * pref.length)
        [ .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * pref.length)))),
          .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * pref.length)))) ] := by
      rw [hdomEq]
      have hr2' : PcExecRange (pc + 8 * pref.length) 8 := pcExecRange_sub hrange (by omega) (by omega)
      have hloC : initialPc ≤ pc + 8 * pref.length := by
        rcases hr2' with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhiC : pc + 8 * pref.length + progBytesLen [
          .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * pref.length)))),
          .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * pref.length))))] ≤
          initialPc + codeSizeLimit := by
        have h8 : progBytesLen [
            .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * pref.length)))),
            .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * pref.length))))] = 8 := by
          rw [progBytesLen_eq_four_mul_steps, progStepsLen_cons, progStepsLen_cons, progStepsLen_nil]; rfl
        rw [h8]
        rcases hr2' with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · exact b
      exact codeAt_preserved_by_ram_write hloC hhiC hcode.2 hramM
    have hsrcLast := hsrcWords pref.length (by simp)
    simp only [List.getElem_append_right (Nat.le_refl _), Nat.sub_self, List.getElem_singleton] at hsrcLast
    have hsrcAdd : BitVec.ofNat 64 srcAddr + BitVec.ofNat 64 (8 * pref.length) =
        BitVec.ofNat 64 (srcAddr + 8 * pref.length) := (BitVec.ofNat_add _ _).symm
    have hsrcAlignLast : (BitVec.ofNat 64 srcAddr + BitVec.ofNat 64 (8 * pref.length)).toNat % 8 = 0 := by
      rw [hsrcAdd, BitVec.toNat_ofNat]
      have hlt : srcAddr + 8 * pref.length < 2 ^ 64 := by
        simp only [sourceBase, heapStart] at hsrcHi; omega
      rw [Nat.mod_eq_of_lt hlt]; omega
    have hsrcWordM : wordStoredAt stM.mem (BitVec.ofNat 64 srcAddr + BitVec.ofNat 64 (8 * pref.length)) w := by
      rw [hsrcAdd]
      apply wordStoredAt_congr hsrcLast.1 fun b hb => hramM _ ?_
      have hlt : srcAddr + 8 * pref.length + b < 2 ^ 64 := by
        simp only [sourceBase, heapStart] at hsrcHi; omega
      rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega
    have hpanStep : panMemStoresHOL (dstBase + BitVec.ofNat 64 (8 * pref.length)) [.word w]
        ordinaryDomain panMid.memory = some panSt1.memory ∧
        panSt1 = { panMid with memory := panSt1.memory } := by
      simp only [Nat.zero_add, applyConstStores] at hpanLast
      cases hm : panMemStoresHOL (dstBase + BitVec.ofNat 64 (8 * pref.length)) [.word w]
          ordinaryDomain panMid.memory with
      | none => simp [hm] at hpanLast
      | some m' =>
        simp only [hm, Option.some.injEq] at hpanLast
        subst hpanLast
        exact ⟨rfl, rfl⟩
    have hffiM : panMid.ffi = panSt.ffi := (applyConstStores_preserves_fields hpanPref).2.2.2.2.2.2.2.2.2.2.2
    obtain ⟨stF, hrunL, hrelF, hpcF, hr2F, hr1F, hfpF, hwsFpF, hwsRaF, hcsF, hshF, hramF⟩ :=
      exec_constCopy_one L decls K hadm env fw aw savedFp savedRa
        (pc + 8 * pref.length) pref.length (by omega)
        (BitVec.ofNat 64 srcAddr) dstBase w panMid panSt1 stM hrelM hpcM hr2M hr1M
        hsrcAlignLast (by rw [hdomEq, hsrcAdd]; exact hsrcLast.2) hsrcWordM hcodeLast
        (pcExecRange_sub hrange (by omega) (by omega))
        (by rwa [hfpM]) (by rwa [hfpM]) hpanStep.1 hpanStep.2
    rw [hffiM] at hrunL
    refine ⟨stF, by simpa only [show 2 * (pref.length + 1) = 2 * pref.length + 2 by omega] using AsmRun.trans hrunM hrunL,
      hrelF, by simpa only [show pc + 8 * (pref.length + 1) = pc + 8 * pref.length + 8 by omega] using hpcF,
      hr2F, hr1F, hfpF.trans hfpM,
      by rwa [hfpM] at hwsFpF, by rwa [hfpM] at hwsRaF,
      callerStackPreserved_trans hcsM (by rwa [hfpM] at hcsF),
      shadowedMemPreserved_trans hshM (by rwa [hfpM] at hshF),
      fun a ha => (hramF a ha).trans (hramM a ha)⟩

private theorem stateRel_updPc_updReg_scratch {σ : Type}
    {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {fw aw : Nat} {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (pc' : BitVec 64) (r : Nat) (v : BitVec 64)
    (h1 : R_BASE ≠ r) (h2 : R_GP ≠ r) (h3 : R_FP ≠ r) (h4 : R_SP ≠ r) :
    StateRel L decls K env fw aw 0 panSt (updPc pc' (updReg r v st)) :=
  ⟨⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
    hrel.codeLoaded,
    by dsimp only [updPc, updReg]; rw [if_neg h1]; exact hrel.regBase,
    by dsimp only [updPc, updReg]; rw [if_neg h2]; exact hrel.regGp,
    by dsimp only [updPc, updReg]; rw [if_neg h3]; exact hrel.fpAligned,
    by dsimp only [updPc, updReg]; rw [if_neg h3]; exact hrel.fpBounds,
    by dsimp only [updPc, updReg]; rw [if_neg h4, if_neg h3]; exact hrel.spEq,
    hrel.ordMem, hrel.globs,
    by dsimp only [updPc, updReg]; rw [if_neg h3]; exact hrel.locals,
    hrel.declsOk⟩

private theorem exec_constCopyLoop_aux {σ : Type} [DecidablePred (ordinaryDomain)]
    (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw : Nat) (savedFp savedRa : BitVec 64) :
    ∀ (bound : Nat) (pc : Nat) (srcAddr : Nat) (dstBase : BitVec 64) (ws : List (BitVec 64)),
    ws.length ≤ bound →
    srcAddr % 8 = 0 → srcAddr + 8 * ws.length < sourceBase →
    ∀ (panSt panSt1 : PanSemStateFiniteExact 64 σ) (st : AsmState 64),
    StateRel L decls K env fw aw 0 panSt st →
    st.pc = BitVec.ofNat 64 pc →
    st.regs R_T2 = BitVec.ofNat 64 srcAddr → st.regs R_T1 = dstBase →
    (∀ (j : Nat) (hj : j < ws.length),
      wordStoredAt st.mem (BitVec.ofNat 64 (srcAddr + 8 * j)) ws[j] ∧
      ∀ b : Nat, b < 8 → st.memDomain (BitVec.ofNat 64 (srcAddr + 8 * j) + BitVec.ofNat 64 b)) →
    CodeAt st.mem st.memDomain pc (emitConstCopyLoop ws.length) →
    PcExecRange pc (4 * constCopyLoopSteps ws.length) →
    wordStoredAt st.mem (st.regs R_FP) savedFp →
    wordStoredAt st.mem (st.regs R_FP + 8) savedRa →
    applyConstStores dstBase 0 ws panSt = some panSt1 →
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi (constCopyLoopSteps ws.length) st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panSt1 st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 4 * constCopyLoopSteps ws.length) ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem := by
  intro bound
  induction bound using Nat.strong_induction_on with
  | h bound ih =>
  intro pc srcAddr dstBase ws hbd hsrc8 hsrcHi panSt panSt1 st hrel hpc hr2 hr1 hsrcWords hcode hrange hwsFp hwsRa hpan
  unfold emitConstCopyLoop at hcode
  unfold constCopyLoopSteps at hrange ⊢
  split_ifs at hcode hrange ⊢ with hle
  · obtain ⟨st', h1, h2, h3, _, _, h6, h7, h8, h9, h10, _⟩ :=
      exec_constCopyChunk L decls K hadm env fw aw savedFp savedRa pc srcAddr dstBase ws
        hle hsrc8 hsrcHi panSt panSt1 st hrel hpc hr2 hr1 hsrcWords hcode
        (by simpa only [show 4 * (2 * ws.length) = 8 * ws.length by omega] using hrange)
        hwsFp hwsRa hpan
    exact ⟨st', h1, h2, by simpa only [show 4 * (2 * ws.length) = 8 * ws.length by omega] using h3,
      h6, h7, h8, h9, h10⟩
  · have htakeLen : (ws.take 255).length = 255 := by simp; omega
    have hdropLen : (ws.drop 255).length = ws.length - 255 := by simp
    have hsplit : ws = ws.take 255 ++ ws.drop 255 := (List.take_append_drop 255 ws).symm
    rw [hsplit] at hpan
    obtain ⟨panM, hpan1, hpan2⟩ := applyConstStores_append dstBase 0 (ws.take 255) (ws.drop 255) panSt panSt1 hpan
    rw [codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨hcChunk, hcAdd⟩, hcRest⟩ := hcode
    have hcb : progBytesLen (emitConstCopyChunk 255) = 2040 := by
      rw [progBytesLen_eq_four_mul_steps, emitConstCopyChunk_steps]
    have hab : progBytesLen [
        .inst (.arith (.binop .add R_T2 R_T2 (.imm 2040))),
        .inst (.arith (.binop .add R_T1 R_T1 (.imm 2040)))] = 8 := by decide
    rw [hcb] at hcAdd
    rw [progBytesLen_append, hcb, hab] at hcRest
    -- Run first 255 words
    obtain ⟨stM, hrunM, hrelM, hpcM, hr2M, hr1M, hfpM, hwsFpM, hwsRaM, hcsM, hshM, hramM⟩ :=
      exec_constCopyChunk L decls K hadm env fw aw savedFp savedRa pc srcAddr dstBase (ws.take 255)
        (by omega) hsrc8 (by omega) panSt panM st hrel hpc hr2 hr1
        (fun j hj => by
          have := hsrcWords j (by omega)
          simpa [List.getElem_take] using this)
        (by rwa [htakeLen]) (by rw [htakeLen]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
        hwsFp hwsRa hpan1
    rw [htakeLen] at hrunM hpcM
    -- Run `addi R_T2, R_T2, 2040` and `addi R_T1, R_T1, 2040`
    have hdomM : stM.memDomain = st.memDomain := by rw [hrelM.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
    have hloAdd : initialPc ≤ pc + 2040 := by
      rcases hrange with ⟨a, _⟩ | ⟨a, _⟩
      · omega
      · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
    have hhiAdd : pc + 2040 + 8 ≤ initialPc + codeSizeLimit := by
      rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
      · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
      · omega
    have hcAddM : CodeAt stM.mem stM.memDomain (pc + 2040)
        [ .inst (.arith (.binop .add R_T2 R_T2 (.imm 2040))),
          .inst (.arith (.binop .add R_T1 R_T1 (.imm 2040))) ] := by
      rw [hdomM]; exact codeAt_preserved_by_ram_write hloAdd (by rw [hab]; exact hhiAdd) hcAdd hramM
    obtain ⟨hca1, hca2⟩ := codeAt_cons.mp hcAddM
    have hba1 : instBytes (.inst (.arith (.binop .add R_T2 R_T2 (.imm 2040)))) = 4 := by decide
    rw [hba1] at hca2
    have hrunA1 := exec_addi decls K stM panSt.ffi (pc + 2040) R_T2 R_T2 2040
      hrelM.okBase (by simpa using hpcM) (codeAt_cons.mpr ⟨hca1, codeAt_nil _ _ _⟩)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) (by decide)
    let stA1 := updPc (BitVec.ofNat 64 (pc + 2040 + 4)) (updReg R_T2 (stM.regs R_T2 + 2040) stM)
    have hokA1 : AsmOkBase (mkSubmission decls K) stA1 :=
      ⟨hrelM.okBase.memDomain_eq, hrelM.okBase.lr_eq, hrelM.okBase.be_eq, hrelM.okBase.align_eq, hrelM.okBase.not_failed⟩
    have hrunA2 := exec_addi decls K stA1 panSt.ffi (pc + 2040 + 4) R_T1 R_T1 2040
      hokA1 rfl hca2 (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) (by decide)
    let stA2 := updPc (BitVec.ofNat 64 (pc + 2040 + 4 + 4)) (updReg R_T1 (stA1.regs R_T1 + 2040) stA1)
    have hfpA2 : stA2.regs R_FP = st.regs R_FP := by
      dsimp only [stA2, stA1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hfpM
    have hrelA1 : StateRel L decls K env fw aw 0 panM stA1 :=
      stateRel_updPc_updReg_scratch hrelM _ R_T2 _ (by decide) (by decide) (by decide) (by decide)
    have hrelA2 : StateRel L decls K env fw aw 0 panM stA2 :=
      stateRel_updPc_updReg_scratch hrelA1 _ R_T1 _ (by decide) (by decide) (by decide) (by decide)
    have hpan2' : applyConstStores (dstBase + 2040) 0 (ws.drop 255) panM = some panSt1 := by
      have h2040 : (2040 : BitVec 64) = BitVec.ofNat 64 2040 := rfl
      rw [h2040, ← applyConstStores_shift dstBase 2040 (ws.drop 255) 0 panM]
      simpa only [htakeLen] using hpan2
    have hcodeRestM : CodeAt stA2.mem stA2.memDomain (pc + 2048) (emitConstCopyLoop (ws.drop 255).length) := by
      have hdomA2 : stA2.memDomain = st.memDomain := hdomM
      change CodeAt stM.mem stA2.memDomain _ _
      rw [hdomA2, hdropLen]
      have hloR : initialPc ≤ pc + 2048 := by omega
      have hhiR : pc + 2048 + progBytesLen (emitConstCopyLoop (ws.length - 255)) ≤ initialPc + codeSizeLimit := by
        rw [progBytesLen_eq_four_mul_steps, emitConstCopyLoop_steps]
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      exact codeAt_preserved_by_ram_write hloR hhiR (by simpa only [show pc + (2040 + 8) = pc + 2048 by omega] using hcRest) hramM
    have hffiM : panM.ffi = panSt.ffi := (applyConstStores_preserves_fields hpan1).2.2.2.2.2.2.2.2.2.2.2
    have hr2A2 : stA2.regs R_T2 = BitVec.ofNat 64 (srcAddr + 2040) := by
      dsimp only [stA2, stA1, updPc, updReg]
      rw [if_neg (by decide), if_pos rfl, hr2M]
      exact (BitVec.ofNat_add srcAddr 2040).symm
    have hr1A2 : stA2.regs R_T1 = dstBase + 2040 := by
      dsimp only [stA2, stA1, updPc, updReg]
      rw [if_pos rfl, if_neg (by decide), hr1M]
    obtain ⟨stF, hrunRest, hrelF, hpcF, hfpF, hwsFpF, hwsRaF, hcsF, hshF⟩ :=
      ih (ws.length - 255) (by omega) (pc + 2048) (srcAddr + 2040)
        (dstBase + 2040) (ws.drop 255) (by rw [hdropLen]) (by omega) (by rw [hdropLen]; omega) panM panSt1 stA2
        hrelA2 (by simp [stA2, updPc, Nat.add_assoc]) hr2A2 hr1A2
        (fun j hj => by
          have hj' : 255 + j < ws.length := by rw [hdropLen] at hj; omega
          have hw := hsrcWords (255 + j) hj'
          have haddrEq : srcAddr + 2040 + 8 * j = srcAddr + 8 * (255 + j) := by omega
          rw [haddrEq, List.getElem_drop]
          refine ⟨wordStoredAt_congr hw.1 fun b hb => hramM _ ?_, fun b hb => by change stM.memDomain _; rw [hdomM]; exact hw.2 b hb⟩
          have hlt : srcAddr + 8 * (255 + j) + b < 2 ^ 64 := by
            simp only [sourceBase] at hsrcHi; omega
          rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega)
        hcodeRestM (by rw [hdropLen]; exact pcExecRange_sub hrange (by omega) (by omega))
        (by rw [hfpA2]; exact hwsFpM)
        (by rw [hfpA2]; exact hwsRaM)
        hpan2'
    rw [hdropLen] at hrunRest hpcF
    rw [hffiM] at hrunRest
    refine ⟨stF,
      by simpa only [show 2 * 255 + 1 + 1 + constCopyLoopSteps (ws.length - 255) =
          512 + constCopyLoopSteps (ws.length - 255) by omega] using
        AsmRun.trans (AsmRun.trans (AsmRun.trans hrunM hrunA1) hrunA2) hrunRest,
      hrelF,
      by simpa only [show pc + 2048 + 4 * constCopyLoopSteps (ws.length - 255) =
          pc + 4 * (512 + constCopyLoopSteps (ws.length - 255)) by omega] using hpcF,
      hfpF.trans hfpA2, by rwa [hfpA2] at hwsFpF, by rwa [hfpA2] at hwsRaF,
      callerStackPreserved_trans hcsM (by rwa [hfpA2] at hcsF),
      shadowedMemPreserved_trans hshM (by rwa [hfpA2] at hshF)⟩

private theorem exec_constCopyLoop {σ : Type} [DecidablePred (ordinaryDomain)]
    (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw : Nat) (savedFp savedRa : BitVec 64)
    (pc : Nat) (srcAddr : Nat) (dstBase : BitVec 64) (ws : List (BitVec 64))
    (hsrc8 : srcAddr % 8 = 0) (hsrcHi : srcAddr + 8 * ws.length < sourceBase)
    (panSt panSt1 : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hr2 : st.regs R_T2 = BitVec.ofNat 64 srcAddr) (hr1 : st.regs R_T1 = dstBase)
    (hsrcWords : ∀ (j : Nat) (hj : j < ws.length),
      wordStoredAt st.mem (BitVec.ofNat 64 (srcAddr + 8 * j)) ws[j] ∧
      ∀ b : Nat, b < 8 → st.memDomain (BitVec.ofNat 64 (srcAddr + 8 * j) + BitVec.ofNat 64 b))
    (hcode : CodeAt st.mem st.memDomain pc (emitConstCopyLoop ws.length))
    (hrange : PcExecRange pc (4 * constCopyLoopSteps ws.length))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpan : applyConstStores dstBase 0 ws panSt = some panSt1) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi (constCopyLoopSteps ws.length) st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panSt1 st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 4 * constCopyLoopSteps ws.length) ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem :=
  exec_constCopyLoop_aux L decls K hadm env fw aw savedFp savedRa
    ws.length pc srcAddr dstBase ws (Nat.le_refl _) hsrc8 hsrcHi
    panSt panSt1 st hrel hpc hr2 hr1 hsrcWords hcode hrange hwsFp hwsRa hpan

/-- Main execution lemma for a matched ROM constant-store chain (`compileConstStoreChain`). -/
theorem exec_constStoreChain {σ : Type} [DecidablePred (ordinaryDomain)]
    (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hL : L = buildLayout decls)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw curPc gi poolOff : Nat)
    (savedFp savedRa : BitVec 64)
    (g : MlS) (ws : List (BitVec 64))
    (panSt panStMid : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hgi : L.globalIdx g = some gi)
    (hlu : L.lookupConstChain g ws = some poolOff)
    (hcode : CodeAt st.mem st.memDomain curPc (compileConstStoreChain gi poolOff ws.length))
    (hrange : PcExecRange curPc (constStoreChainBytes poolOff ws.length))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (base : BitVec 64)
    (hgPan : panSt.globals.lookup g = some (.val (.word base)))
    (hpan : applyConstStores base 0 ws panSt = some panStMid) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi (constStoreChainSteps poolOff ws.length) st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panStMid st' ∧
      st'.pc = BitVec.ofNat 64 (curPc + constStoreChainBytes poolOff ws.length) ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem := by
  have hget : L.globals[gi]? = some g := listIdxOf_getElem? hgi
  have hgiLt : gi < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hget).1 hrel.globs.1
  obtain ⟨wg, hgLu, hwsG⟩ := hrel.globs.2.2 gi g hget
  rw [hgPan, Option.some.injEq] at hgLu
  have hwgEq : wg = base := by cases hgLu; rfl
  subst hwgEq
  -- Pool words loaded in ROM
  have hluB : (buildLayout decls).lookupConstChain g ws = some poolOff := hL ▸ hlu
  obtain ⟨hpoolMod8, hpoolWords⟩ := constPool_words_of_lookup hrel.codeLoaded.2.2.1 hluB
  -- Bound `constPoolPc + poolOff + 8 * ws.length < sourceBase`
  have hpoolEnd : constPoolPc + poolOff + 8 * ws.length < sourceBase := by
    have hlim : (compileProgramBytes decls).length ≤ codeSizeLimit := hadm.code_limit
    have hlen : (buildLayout decls).constPoolLen ≤ codeSizeLimit := by
      unfold compileProgramBytes at hlim
      simp only [List.length_append, List.flatMap_append] at hlim
      rw [constChainsBytes_length] at hlim
      change constChainsByteLen (buildLayout decls).constChains ≤ codeSizeLimit
      omega
    have hlePool : poolOff + 8 * ws.length ≤ (buildLayout decls).constPoolLen := by
      unfold ProgLayout.lookupConstChain at hluB
      cases hf : (buildLayout decls).constChains.find? (fun e => e.1 == g) with
      | none => simp [hf] at hluB
      | some e =>
        rcases e with ⟨g0, off0, ws0⟩
        simp only [hf] at hluB; split_ifs at hluB with hws; simp at hluB; subst hluB
        have hwsEq : ws0 = ws := beq_iff_eq.mp hws; subst hwsEq
        have hmem := List.mem_of_find?_eq_some hf
        have hpack := buildLayout_constChains_packed decls
        suffices ∀ (cs : List (MlS × Nat × List (BitVec 64))) (b : Nat),
            ConstChainsPacked b cs → (g0, off0, ws0) ∈ cs → off0 + 8 * ws0.length ≤ b + constChainsByteLen cs from
          by simpa only [Nat.zero_add, ProgLayout.constPoolLen] using this _ 0 hpack hmem
        intro cs b hp hm
        induction cs generalizing b with
        | nil => cases hm
        | cons c rest ih =>
          rcases c with ⟨_, _, wsc⟩
          rcases hp with ⟨hbEq, hp'⟩
          simp only [List.mem_cons, Prod.mk.injEq] at hm
          simp only [constChainsByteLen]
          rcases hm with ⟨_, rfl, rfl⟩ | hr
          · omega
          · have := ih (b + 8 * wsc.length) hp' hr; omega
    have hce := codeEnd_le_sourceBase
    simp only [constPoolPc, bootstrapAnchorPc, initialPc, codeSizeLimit, sourceBase, heapStart] at hlen hlePool hce ⊢
    omega
  -- Split `compileConstStoreChain`
  unfold compileConstStoreChain at hcode
  rw [codeAt_append] at hcode
  obtain ⟨hcPref, hcLoop⟩ := hcode
  obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcPref
  have hb1 : instBytes (.inst (.mem .load R_T1 (.addr R_GP (BitVec.ofNat 64 (8 * gi))))) = 4 := by
    rw [instBytes_eq_four_mul]; rfl
  have hb2 : instBytes (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))) =
      4 * instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))) :=
    instBytes_eq_four_mul _
  rw [hb1] at hc2
  have hprefB : progBytesLen [
      .inst (.mem .load R_T1 (.addr R_GP (BitVec.ofNat 64 (8 * gi)))),
      .inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))] =
      4 + 4 * instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))) := by
    rw [progBytesLen_cons, progBytesLen_cons, progBytesLen_nil, hb1, hb2]; omega
  rw [hprefB] at hcLoop
  unfold constStoreChainBytes constStoreChainSteps at hrange ⊢
  -- Step 1: `ld R_T1, (8*gi)(R_GP)`
  have hgpAlign : (st.regs R_GP + BitVec.ofNat 64 (8 * gi)).toNat % 8 = 0 := by
    rw [hrel.regGp, ← BitVec.ofNat_add, BitVec.toNat_ofNat]
    have hlt : heapEnd + 8 * gi < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgiLt ⊢; omega
    rw [Nat.mod_eq_of_lt hlt]
    have : heapEnd % 8 = 0 := by decide
    omega
  have hgpDom : ∀ b : Nat, b < 8 → st.memDomain (st.regs R_GP + BitVec.ofNat 64 (8 * gi) + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hrel.okBase.memDomain_eq, hrel.regGp, ← BitVec.ofNat_add, ← BitVec.ofNat_add]
    apply globalByte_in_programDomain _ hadm
    unfold inGlobalsBytes
    have hlt : heapEnd + 8 * gi + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgiLt ⊢; omega
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgiLt ⊢; omega
  have hrun1 := exec_load64 decls K st panSt.ffi curPc R_T1 R_GP (BitVec.ofNat 64 (8 * gi)) wg
    hrel.okBase hpc (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    (by decide) (by decide) (globalOffset_ok gi hgiLt) hgpAlign hgpDom
    (by rw [hrel.regGp, ← BitVec.ofNat_add]; exact hwsG)
  let st1 := updPc (BitVec.ofNat 64 (curPc + 4)) (updReg R_T1 wg st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩
  -- Step 2: `const R_T2, (constPoolPc + poolOff)`
  have hrun2 := exec_const decls K st1 panSt.ffi (curPc + 4) R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff))
    hok1 rfl hc2 (by rw [hb2]; exact pcExecRange_sub hrange (by omega) (by omega)) (by decide)
  let st2 := updPc (BitVec.ofNat 64 (curPc + 4 + instBytes (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff))))))
    (updReg R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)) st1)
  have hfp2 : st2.regs R_FP = st.regs R_FP := by
    dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]
  have hrel2 : StateRel L decls K env fw aw 0 panSt st2 :=
    ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
      hrel.codeLoaded,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hrel.regBase,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hrel.regGp,
      by rw [hfp2]; exact hrel.fpAligned,
      by rw [hfp2]; exact hrel.fpBounds,
      by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hrel.spEq,
      hrel.ordMem, hrel.globs, by rw [hfp2]; exact hrel.locals,
      hrel.declsOk⟩
  -- Step 3: `emitConstCopyLoop ws.length`
  have hcp8 : constPoolPc % 8 = 0 := by decide
  obtain ⟨stF, hrunLoop, hrelF, hpcF, hfpF, hwsFpF, hwsRaF, hcsF, hshF⟩ :=
    exec_constCopyLoop L decls K hadm env fw aw savedFp savedRa
      (curPc + (4 + 4 * instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff))))))
      (constPoolPc + poolOff) wg ws
      (by omega)
      hpoolEnd panSt panStMid st2 hrel2
      (by simp [st2, updPc, hb2, Nat.add_assoc])
      (by dsimp only [st2, updPc, updReg]; rw [if_pos rfl])
      (by dsimp only [st2, st1, updPc, updReg]; rw [if_neg (by decide), if_pos rfl])
      (fun j hj => by
        have hp := hpoolWords j hj
        exact ⟨hp.1, fun b hb => by change st.memDomain _; exact hp.2 b hb⟩)
      hcLoop (pcExecRange_sub hrange (by omega) (by omega))
      (by rw [hfp2]; exact hwsFp)
      (by rw [hfp2]; exact hwsRa)
      hpan
  refine ⟨stF,
    by simpa only [Nat.add_assoc] using AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunLoop,
    hrelF,
    by simpa only [show curPc + (4 + 4 * instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff))))) +
        4 * constCopyLoopSteps ws.length =
        curPc + 4 * (1 + instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))) +
          constCopyLoopSteps ws.length) by omega] using hpcF,
    hfpF.trans hfp2, by rwa [hfp2] at hwsFpF, by rwa [hfp2] at hwsRaF,
    by rwa [hfp2] at hcsF, by rwa [hfp2] at hshF⟩

end InitECandidate.Solver.PanDirect
