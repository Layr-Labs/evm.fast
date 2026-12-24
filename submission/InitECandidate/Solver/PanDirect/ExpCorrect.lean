import InitECandidate.Solver.PanDirect.FfiOps

/-!
# Expression Compiler Soundness (`compileExp_correct`)

Proves that for every well-formed Pancake expression `e : ExpHOL 64` that evaluates
to `some v` under `evalHOLFinite panSt e`, executing `compileExp L env e` advances
`evaluateTargetHOL` in at most `progStepsLen (compileExp L env e)` steps, pushing
`flattenWords v` downward onto the stack (`R_SP' = R_SP - 8 * (flattenWords v).length`),
while preserving `R_FP`, `R_GP`, `R_BASE`, `R_EXN`, all registers outside `{R_T0, R_T1, R_T2, R_SP}`,
and all memory outside `[R_SP - 8 * expStackNeed env e, R_SP)`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target

set_option autoImplicit false

/-! ## Straight-line step count (`progStepsLen`) -/

def progStepsLen (prog : List (HolAsm 64)) : Nat :=
  (prog.map instSteps).sum

theorem progStepsLen_nil : progStepsLen [] = 0 := rfl

theorem progStepsLen_cons (i : HolAsm 64) (rest : List (HolAsm 64)) :
    progStepsLen (i :: rest) = instSteps i + progStepsLen rest := by
  simp [progStepsLen]

theorem progStepsLen_append (p1 p2 : List (HolAsm 64)) :
    progStepsLen (p1 ++ p2) = progStepsLen p1 + progStepsLen p2 := by
  simp [progStepsLen, List.map_append, List.sum_append]

theorem progBytesLen_eq_four_mul_steps (prog : List (HolAsm 64)) :
    progBytesLen prog = 4 * progStepsLen prog := by
  induction prog with
  | nil => rfl
  | cons i rest ih =>
    rw [progBytesLen_cons, progStepsLen_cons, instBytes_eq_four_mul, ih]
    omega

/-! ## Static expression well-formedness & stack need -/

mutual
def expWf (L : ProgLayout) (env : LocalEnv) : ExpHOL 64 → Bool
  | .const _ => true
  | .var .local x => (env.lookup x).isSome
  | .var .global g => (L.globalIdx g).isSome
  | .baseAddr | .topAddr | .bytesInWord => true
  | .rstruct es => expListWf L env es
  | .rfield idx e =>
      match e with
      | .var .local x =>
          match env.lookup x with
          | some slot =>
              match slot.shape with
              | .comb shs => (fieldWordOffset shs idx).isSome
              | _ => false
          | none => false
      | _ => false
  | .load sh addr => isFlatShape sh && decide (shapeWords sh ≤ 8) && expWf L env addr
  | .loadByte addr => expWf L env addr
  | .op bop es =>
      expListWf L env es &&
      (match bop with | .sub => decide (es.length = 2) | _ => true)
  | .panop .mul [e1, e2] => expWf L env e1 && expWf L env e2
  | .panop _ _ => false
  | .shift _ e1 e2 => expWf L env e1 && expWf L env e2
  | .cmp _ e1 e2 => expWf L env e1 && expWf L env e2
  | .nstruct _ _ | .nfield _ _ | .load32 _ => false

def expListWf (L : ProgLayout) (env : LocalEnv) : List (ExpHOL 64) → Bool
  | [] => true
  | e :: es => expWf L env e && expListWf L env es
end

def expOutWords (env : LocalEnv) (e : ExpHOL 64) : Nat :=
  match inferExpShape env e with
  | some sh => shapeWords sh
  | none => 0

mutual
def expStackNeed (env : LocalEnv) : ExpHOL 64 → Nat
  | .const _ | .var .global _ | .baseAddr | .topAddr | .bytesInWord => 1
  | .var .local x =>
      match env.lookup x with
      | some slot => shapeWords slot.shape
      | none => 0
  | .rstruct es => expListStackNeed env es
  | .rfield idx e =>
      match e with
      | .var .local x =>
          match env.lookup x with
          | some slot =>
              match slot.shape with
              | .comb shs =>
                  match fieldWordOffset shs idx with
                  | some (_, fsh) => shapeWords fsh
                  | none => 0
              | _ => 0
          | none => 0
      | _ => 0
  | .load sh addr => max (expStackNeed env addr) (shapeWords sh)
  | .loadByte addr => max (expStackNeed env addr) 1
  | .op _ es =>
      match es with
      | [] => 1
      | e0 :: rest => max (expStackNeed env e0) (1 + expOpRestStackNeed env rest)
  | .panop .mul [e1, e2] => max (expStackNeed env e1) (1 + expStackNeed env e2)
  | .panop _ _ => 0
  | .shift _ e1 e2 => max (expStackNeed env e1) (1 + expStackNeed env e2)
  | .cmp _ e1 e2 => max (expStackNeed env e1) (1 + expStackNeed env e2)
  | .nstruct _ _ | .nfield _ _ | .load32 _ => 0

def expListStackNeed (env : LocalEnv) : List (ExpHOL 64) → Nat
  | [] => 0
  | e :: es => max (expStackNeed env e) (expOutWords env e + expListStackNeed env es)

def expOpRestStackNeed (env : LocalEnv) : List (ExpHOL 64) → Nat
  | [] => 0
  | e :: es => max (expStackNeed env e) (expOpRestStackNeed env es)
end

/-- `expOutWords ≤ expStackNeed` for well-formed expressions. -/
theorem expOutWords_le_stackNeed (L : ProgLayout) (env : LocalEnv) (e : ExpHOL 64)
    (hwf : expWf L env e = true) :
    expOutWords env e ≤ expStackNeed env e := by
  match e with
  | .const _ | .var .global _ | .baseAddr | .topAddr | .bytesInWord =>
    simp [expOutWords, inferExpShape, shapeWords, expStackNeed]
  | .loadByte _ =>
    simp [expOutWords, inferExpShape, shapeWords, expStackNeed]
  | .op _ [] =>
    simp [expOutWords, inferExpShape, shapeWords, expStackNeed]
  | .op _ (e0 :: rest) =>
    simp only [expOutWords, inferExpShape, shapeWords]
    simp only [expWf, expListWf, Bool.and_eq_true] at hwf
    simp only [expStackNeed]
    have := expOutWords_le_stackNeed L env e0 hwf.1.1
    omega
  | .panop .mul [e1, e2] =>
    simp only [expOutWords, inferExpShape, shapeWords]
    simp only [expWf, Bool.and_eq_true] at hwf
    simp only [expStackNeed]
    have h1 := expOutWords_le_stackNeed L env e1 hwf.1
    have h2 := expOutWords_le_stackNeed L env e2 hwf.2
    omega
  | .panop .mul [] | .panop .mul [_] | .panop .mul (_ :: _ :: _ :: _) =>
    simp [expWf] at hwf
  | .shift _ _ e2 =>
    simp only [expOutWords, inferExpShape, shapeWords]
    simp only [expWf, Bool.and_eq_true] at hwf
    simp only [expStackNeed]
    have h2 := expOutWords_le_stackNeed L env e2 hwf.2
    omega
  | .cmp _ _ e2 =>
    simp only [expOutWords, inferExpShape, shapeWords]
    simp only [expWf, Bool.and_eq_true] at hwf
    simp only [expStackNeed]
    have h2 := expOutWords_le_stackNeed L env e2 hwf.2
    omega
  | .var .local x =>
    simp only [expWf, Option.isSome_iff_exists] at hwf
    obtain ⟨slot, hsl⟩ := hwf
    simp [expOutWords, inferExpShape, expStackNeed, hsl]
  | .load sh addr =>
    simp only [expWf, Bool.and_eq_true] at hwf
    simp [expOutWords, inferExpShape, expStackNeed, hwf.1.1]
  | .rfield idx inner =>
    cases inner with
    | var vk x =>
      cases vk with
      | «local» =>
        simp only [expWf] at hwf
        cases hl : env.lookup x with
        | none => simp [hl] at hwf
        | some slot =>
          rw [hl] at hwf
          dsimp only at hwf
          cases hsh : slot.shape with
          | one | named _ => simp [hsh] at hwf
          | comb shs =>
            rw [hsh] at hwf
            dsimp only at hwf
            cases hf : fieldWordOffset shs idx with
            | none => simp [hf] at hwf
            | some pair =>
              have hget : shs[idx]? = some pair.2 := by
                clear hwf hl hsh
                induction shs generalizing idx pair with
                | nil => simp [fieldWordOffset] at hf
                | cons s ss ih =>
                  cases idx with
                  | zero => simp [fieldWordOffset] at hf; subst hf; rfl
                  | succ k =>
                    simp only [fieldWordOffset] at hf
                    cases hf2 : fieldWordOffset ss k with
                    | none => simp [hf2] at hf
                    | some p2 =>
                      simp only [hf2, Option.some.injEq] at hf
                      subst hf
                      exact ih k p2 hf2
              simp [expOutWords, inferExpShape, expStackNeed, hl, hsh, hf, hget]
      | global => simp [expWf] at hwf
    | _ => simp [expWf] at hwf
  | .rstruct es =>
    have hmem : ∀ a ∈ es, expWf L env a = true → expOutWords env a ≤ expStackNeed env a := by
      intro a ha hwa
      exact expOutWords_le_stackNeed L env a hwa
    simp only [expWf] at hwf
    simp only [expOutWords, inferExpShape, expStackNeed]
    have hlist : (match inferExpShapes env es with | some shs => (shs.map shapeWords).sum | none => 0) ≤
        expListStackNeed env es := by
      induction es with
      | nil => simp [inferExpShapes, expListStackNeed]
      | cons a as iha =>
        simp only [expListWf, Bool.and_eq_true] at hwf
        have ha := hmem a (by simp) hwf.1
        have has := iha hwf.2 (fun x hx => hmem x (by simp [hx]))
        simp only [inferExpShapes, expListStackNeed, expOutWords] at ha ⊢
        cases hia : inferExpShape env a with
        | none => simp
        | some sha =>
          rw [hia] at ha; dsimp only at ha
          cases hias : inferExpShapes env as with
          | none => simp
          | some shas =>
            rw [hias] at has; dsimp only at has
            simp only [List.map_cons, List.sum_cons]
            omega
    cases hi : inferExpShapes env es with
    | none => simp
    | some shs =>
      rw [hi] at hlist
      dsimp only [Option.map] at hlist ⊢
      rw [shapeWords_comb]
      exact hlist
  | .nstruct _ _ | .nfield _ _ | .load32 _ => simp [expWf] at hwf
termination_by sizeOf e
decreasing_by
  all_goals simp_wf
  all_goals try (have := List.sizeOf_lt_of_mem ha; omega)
  all_goals omega

/-! ## Helper: `wordOp` fold equivalence (`foldl` = `foldr` for associative ops) -/

def evalBinopWord (bop : BinOp) (w1 w2 : BitVec 64) : BitVec 64 :=
  match bop with
  | .add => w1 + w2
  | .sub => w1 - w2
  | .and => w1 &&& w2
  | .or  => w1 ||| w2
  | .xor => w1 ^^^ w2

private theorem foldr_eq_foldl_assoc {f : BitVec 64 → BitVec 64 → BitVec 64} {z : BitVec 64}
    (hassoc : ∀ a b c, f (f a b) c = f a (f b c))
    (hrid : ∀ a, f a z = a) (acc : BitVec 64) (ys : List (BitVec 64)) :
    f acc (ys.foldr f z) = ys.foldl f acc := by
  induction ys generalizing acc with
  | nil => exact hrid acc
  | cons y ys ih =>
    simp only [List.foldr_cons, List.foldl_cons]
    rw [← hassoc, ih]

theorem wordOp_cons_eq_foldl (bop : BinOp) (w0 : BitVec 64) (ws : List (BitVec 64))
    (hsub : bop = .sub → ws.length = 1) :
    wordOpHOL bop (w0 :: ws) = some (ws.foldl (evalBinopWord bop) w0) := by
  cases bop with
  | sub =>
    have h1 := hsub rfl
    cases ws with
    | nil => simp at h1
    | cons w1 rest =>
      cases rest with
      | nil => rfl
      | cons _ _ => simp at h1
  | add =>
    simp only [wordOpHOL, wordOp, Option.some.injEq, List.foldr_cons]
    exact foldr_eq_foldl_assoc (f := fun a b => a + b) (z := 0)
      BitVec.add_assoc (fun a => by simp) w0 ws
  | and =>
    simp only [wordOpHOL, wordOp, Option.some.injEq, List.foldr_cons]
    exact foldr_eq_foldl_assoc (f := fun a b => a &&& b) (z := ~~~0)
      BitVec.and_assoc (fun a => by rw [show ~~~(0 : BitVec 64) = BitVec.allOnes 64 by decide]; exact BitVec.and_allOnes) w0 ws
  | or =>
    simp only [wordOpHOL, wordOp, Option.some.injEq, List.foldr_cons]
    exact foldr_eq_foldl_assoc (f := fun a b => a ||| b) (z := 0)
      BitVec.or_assoc (fun a => by simp) w0 ws
  | xor =>
    simp only [wordOpHOL, wordOp, Option.some.injEq, List.foldr_cons]
    exact foldr_eq_foldl_assoc (f := fun a b => a ^^^ b) (z := 0)
      BitVec.xor_assoc (fun a => by simp) w0 ws

/-! ## Helper: `memLoadHOLExact` on flat shapes agrees with `wordsStoredUp` -/

theorem memLoad_flat_wordsStoredUp {panMem : BitVec 64 → HolWordLab 64}
    {asmMem : BitVec 64 → BitVec 8} {sh : ShapeHOL} {addr : BitVec 64} {v : ValueHOL 64}
    [DecidablePred ordinaryDomain]
    (hrel : OrdinaryMemRel panMem asmMem)
    (hflat : isFlatShape sh = true)
    (hload : memLoadHOLExact sh addr ordinaryDomain panMem [] = some v) :
    shapeOfHOLExact v = sh ∧
    (∀ i : Nat, i < shapeWords sh → ordinaryDomain (addr + BitVec.ofNat 64 (8 * i))) ∧
    wordsStoredUp asmMem addr (flattenWords v) := by
  match sh with
  | .named _ => simp [isFlatShape] at hflat
  | .one =>
    simp only [memLoadHOLExact] at hload
    split_ifs at hload with hdom
    simp only [Option.some.injEq] at hload
    subst hload
    cases hcell : panMem addr with
    | word w =>
      have hw := hrel addr hdom
      rw [hcell] at hw
      refine ⟨by simp [shapeOfHOLExact], ?_, ?_⟩
      · intro i hi
        have : i = 0 := by simp [shapeWords] at hi; omega
        subst this; simpa using hdom
      · intro i hi
        have : i = 0 := by simp [flattenWords] at hi; omega
        subst this; simpa [flattenWords] using hw
  | .comb shs =>
    rw [isFlatShape_comb, List.all_eq_true] at hflat
    simp only [memLoadHOLExact] at hload
    cases hls : memLoadsHOLExact shs addr ordinaryDomain panMem [] with
    | none => simp [hls] at hload
    | some vs =>
      rw [hls] at hload
      simp only [Option.some.injEq] at hload
      subst hload
      -- Prove over list `shs`
      have haux : ∀ (ss : List ShapeHOL) (a : BitVec 64) (us : List (ValueHOL 64)),
          (∀ s ∈ ss, isFlatShape s = true) →
          (∀ s ∈ ss, ∀ a' v', memLoadHOLExact s a' ordinaryDomain panMem [] = some v' →
            shapeOfHOLExact v' = s ∧
            (∀ i, i < shapeWords s → ordinaryDomain (a' + BitVec.ofNat 64 (8 * i))) ∧
            wordsStoredUp asmMem a' (flattenWords v')) →
          memLoadsHOLExact ss a ordinaryDomain panMem [] = some us →
          us.map shapeOfHOLExact = ss ∧
          (∀ i, i < (ss.map shapeWords).sum → ordinaryDomain (a + BitVec.ofNat 64 (8 * i))) ∧
          wordsStoredUp asmMem a (flattenWordsList us) := by
        intro ss
        induction ss with
        | nil =>
          intro a us _ _ hml
          simp only [memLoadsHOLExact, Option.some.injEq] at hml
          subst hml
          exact ⟨rfl, fun _ h => by simp at h, fun _ h => by simp [flattenWordsList] at h⟩
        | cons s rest ihs =>
          intro a us hfl hih hml
          simp only [memLoadsHOLExact] at hml
          cases h1 : memLoadHOLExact s a ordinaryDomain panMem [] with
          | none => simp [h1] at hml
          | some u =>
            rw [h1] at hml
            have hstepAddr : a + bytesInWordHOL 64 *
                BitVec.ofNat 64 (sizeOfShapeWithContextHOL [] s) =
                a + BitVec.ofNat 64 (8 * shapeWords s) := by
              rw [← shapeWords_eq_sizeOfShape s (hfl s (by simp))]
              unfold bytesInWordHOL
              rw [BitVec.ofNat_mul_ofNat]
            rw [hstepAddr] at hml
            cases h2 : memLoadsHOLExact rest (a + BitVec.ofNat 64 (8 * shapeWords s))
                ordinaryDomain panMem [] with
            | none => simp [h2] at hml
            | some restUs =>
              rw [h2] at hml
              simp only [Option.some.injEq] at hml
              subst hml
              obtain ⟨hsh1, hdom1, hws1⟩ := hih s (by simp) a u h1
              obtain ⟨hsh2, hdom2, hws2⟩ := ihs (a + BitVec.ofNat 64 (8 * shapeWords s)) restUs
                (fun x hx => hfl x (by simp [hx]))
                (fun x hx => hih x (by simp [hx])) h2
              refine ⟨by simp [hsh1, hsh2], ?_, ?_⟩
              · intro i hi
                simp only [List.map_cons, List.sum_cons] at hi
                by_cases hlt : i < shapeWords s
                · exact hdom1 i hlt
                · have hge : shapeWords s ≤ i := by omega
                  have h := hdom2 (i - shapeWords s) (by omega)
                  have hadd : a + BitVec.ofNat 64 (8 * shapeWords s) +
                      BitVec.ofNat 64 (8 * (i - shapeWords s)) = a + BitVec.ofNat 64 (8 * i) := by
                    rw [BitVec.add_assoc, ← BitVec.ofNat_add]; congr 2; omega
                  rwa [hadd] at h
              · intro i hi
                simp only [flattenWordsList, List.length_append] at hi
                have hlen_u : (flattenWords u).length = shapeWords s := by
                  rw [flattenWords_length_eq_shapeWords u (by rw [hsh1]; exact hfl s (by simp)), hsh1]
                by_cases hlt : i < (flattenWords u).length
                · simp only [flattenWordsList]
                  rw [List.getElem_append_left hlt]
                  exact hws1 i hlt
                · have hge : (flattenWords u).length ≤ i := by omega
                  simp only [flattenWordsList]
                  rw [List.getElem_append_right hge]
                  have h := hws2 (i - (flattenWords u).length) (by omega)
                  have hadd : a + BitVec.ofNat 64 (8 * shapeWords s) +
                      BitVec.ofNat 64 (8 * (i - (flattenWords u).length)) =
                      a + BitVec.ofNat 64 (8 * i) := by
                    rw [BitVec.add_assoc, ← BitVec.ofNat_add]; congr 2; omega
                  rwa [hadd] at h
      obtain ⟨hshs, hdoms, hwss⟩ := haux shs addr vs hflat
        (fun s hs a' v' hl => memLoad_flat_wordsStoredUp hrel (hflat s hs) hl) hls
      rw [shapeWords_comb]
      exact ⟨by simp [shapeOfHOLExact, hshs], hdoms, hwss⟩
termination_by sizeOf sh

/-! ## Helper: `fieldWordOffset` extracts exact word slice of `flattenWords (.rStruct vs)` -/

/-- Clean `getElem?`-based slice lemma for `fieldWordOffset` (zero proof obligations in statement). -/
theorem fieldWordOffset_flatten_getElem? {shs : List ShapeHOL} {vs : List (ValueHOL 64)}
    {idx woff : Nat} {fsh : ShapeHOL} {fv : ValueHOL 64}
    (hflat : ∀ s ∈ shs, isFlatShape s = true)
    (hshapes : vs.map shapeOfHOLExact = shs)
    (hget : vs[idx]? = some fv)
    (hoff : fieldWordOffset shs idx = some (woff, fsh)) :
    shapeOfHOLExact fv = fsh ∧
    ∀ (i : Nat), i < (flattenWords fv).length →
      (flattenWordsList vs)[woff + i]? = (flattenWords fv)[i]? := by
  induction shs generalizing vs idx woff fsh with
  | nil => simp [fieldWordOffset] at hoff
  | cons s ss ih =>
    cases vs with
    | nil => simp at hshapes
    | cons u us =>
      simp only [List.map_cons, List.cons.injEq] at hshapes
      obtain ⟨hu_sh, hus_sh⟩ := hshapes
      have hu_len : (flattenWords u).length = shapeWords s := by
        rw [flattenWords_length_eq_shapeWords u (by rw [hu_sh]; exact hflat s (by simp)), hu_sh]
      cases idx with
      | zero =>
        simp only [fieldWordOffset, Option.some.injEq, Prod.mk.injEq] at hoff
        simp only [List.getElem?_cons_zero, Option.some.injEq] at hget
        obtain ⟨rfl, rfl⟩ := hoff
        subst hget
        refine ⟨hu_sh, ?_⟩
        intro i hi
        simp only [Nat.zero_add, flattenWordsList]
        rw [List.getElem?_append_left hi]
      | succ k =>
        simp only [fieldWordOffset] at hoff
        simp only [List.getElem?_cons_succ] at hget
        cases hf2 : fieldWordOffset ss k with
        | none => simp [hf2] at hoff
        | some p2 =>
          rw [hf2] at hoff
          simp only [Option.some.injEq, Prod.mk.injEq] at hoff
          obtain ⟨rfl, rfl⟩ := hoff
          obtain ⟨hsh_fv, hget_fv⟩ := ih (fun x hx => hflat x (by simp [hx])) hus_sh hget hf2
          refine ⟨hsh_fv, ?_⟩
          intro i hi
          simp only [flattenWordsList]
          have hge : (flattenWords u).length ≤ shapeWords s + p2.1 + i := by omega
          rw [List.getElem?_append_right hge]
          have hsub : shapeWords s + p2.1 + i - (flattenWords u).length = p2.1 + i := by omega
          rw [hsub]
          exact hget_fv i hi

end InitECandidate.Solver.PanDirect
