import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck18

/-!
# Guest Verification Shard 24 (`PanDirect/GuestCheck24.lean`)

Proves shard 24 (`bn254_parse_g1 .. bls_fp_dbl`), handling the 892-store constant
initializer `guestFn_bls_consts_init` via linear structural induction on `mkConstStoreChain`
instead of O(N^2)/O(N^3) `cbv` unrolling of `peelConstStores`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang Guest.Software
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

/-! ## Linear structural lemmas for `mkConstStoreChain` -/

private def mkConstStoreChain (g : MlS) (off : Nat) : List (BitVec 64) → ProgHOL 64 → ProgHOL 64
  | [], tail => tail
  | w :: ws, tail =>
      .seq (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w))
        (mkConstStoreChain g (off + 8) ws tail)

private theorem peelConstStores_mkChain (g : MlS) (off : Nat) (ws : List (BitVec 64)) :
    peelConstStores g off (mkConstStoreChain g off ws (.return (.const 0#64))) =
      (ws, .return (.const 0#64)) := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain peelConstStores
    simp only [beq_self_eq_true, Bool.and_self, ↓reduceIte, ih (off + 8)]

private theorem countFrameWords_mkChain_ret0 (g : MlS) (off n : Nat) (ws : List (BitVec 64)) :
    countFrameWords n (mkConstStoreChain g off ws (.return (.const 0#64))) = n := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain countFrameWords
    change max n (countFrameWords n (mkConstStoreChain g (off + 8) ws (.return (.const 0#64)))) = n
    rw [ih (off + 8), Nat.max_self]

private theorem stmtWf_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (inLoop : Bool)
    (g : MlS) (hgi : (L.globalIdx g).isSome = true)
    (off : Nat) (ws : List (BitVec 64)) (tail : ProgHOL 64) :
    stmtWf L env nextSlot inLoop (mkConstStoreChain g off ws tail) =
      stmtWf L env nextSlot inLoop tail := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain
    change (stmtWf L env nextSlot inLoop
        (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w)) &&
      stmtWf L env nextSlot inLoop (mkConstStoreChain g (off + 8) ws tail)) = _
    have hst : stmtWf L env nextSlot inLoop
        (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w)) = true := by
      simp [stmtWf, inferExpShape, expWf, expListWf, isFlatShape, shapeWords, hgi]
    rw [hst, Bool.true_and, ih (off + 8)]

private theorem stmtMaxWhileTickSteps_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (ws : List (BitVec 64)) (tail : ProgHOL 64) :
    stmtMaxWhileTickSteps L env nextSlot (mkConstStoreChain g off ws tail) =
      stmtMaxWhileTickSteps L env nextSlot tail := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain
    change max 0 (stmtMaxWhileTickSteps L env nextSlot (mkConstStoreChain g (off + 8) ws tail)) = _
    rw [Nat.zero_max, ih (off + 8)]

private theorem stmtStackOk_mkChain (L : ProgLayout) (budget : MlS → Nat) (env : LocalEnv)
    (rem : Nat) (hrem : 2 ≤ rem) (g : MlS)
    (off : Nat) (ws : List (BitVec 64)) (tail : ProgHOL 64) :
    stmtStackOk L budget env rem (mkConstStoreChain g off ws tail) =
      stmtStackOk L budget env rem tail := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain
    change (stmtStackOk L budget env rem
        (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w)) &&
      stmtStackOk L budget env rem (mkConstStoreChain g (off + 8) ws tail)) = _
    have hst : stmtStackOk L budget env rem
        (.store (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) (.const w)) = true := by
      have h1 : expStackNeed env (.op .add [.var .global g, .const (BitVec.ofNat 64 off)]) = 2 := by
        simp [expStackNeed, expOpRestStackNeed]
      have h2 : expStackNeed env (.const w) = 1 := rfl
      simp [stmtStackOk, h1, h2, hrem]
    rw [hst, Bool.true_and, ih (off + 8)]

private theorem extractStmtConstChains_ret0 :
    extractStmtConstChains (.return (.const 0#64)) = [] := by
  unfold extractStmtConstChains; rfl

private theorem extractStmtConstChains_mkChain (g : MlS) (w : BitVec 64) (ws : List (BitVec 64))
    (hlen : 64 ≤ 1 + ws.length) :
    extractStmtConstChains (mkConstStoreChain g 0 (w :: ws) (.return (.const 0#64))) = [(g, w :: ws)] := by
  unfold mkConstStoreChain
  conv => lhs; unfold extractStmtConstChains
  simp only [beq_self_eq_true, ↓reduceIte, peelConstStores_mkChain g 8 ws, hlen,
    extractStmtConstChains_ret0]

private theorem stmtBytesAux_skip_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (ws : List (BitVec 64)) (tail : ProgHOL 64) :
    stmtBytesAux L env nextSlot ws.length (mkConstStoreChain g off ws tail) =
      stmtBytesAux L env nextSlot 0 tail := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain
    change stmtBytesAux L env nextSlot ws.length (mkConstStoreChain g (off + 8) ws tail) = _
    exact ih (off + 8)

private theorem stmtBytes_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (gi poolOff : Nat) (w : BitVec 64) (ws : List (BitVec 64))
    (hlen : 64 ≤ 1 + ws.length)
    (hgi : L.globalIdx g = some gi)
    (hlu : L.lookupConstChain g (w :: ws) = some poolOff) :
    stmtBytes L env nextSlot (mkConstStoreChain g 0 (w :: ws) (.return (.const 0#64))) =
      constStoreChainBytes poolOff (1 + ws.length) +
      stmtBytesAux L env nextSlot 0 (.return (.const 0#64)) := by
  have hm : matchConstStoreChain L (mkConstStoreChain g 0 (w :: ws) (.return (.const 0#64))) =
      some (gi, poolOff, w :: ws, .return (.const 0#64)) := by
    unfold mkConstStoreChain matchConstStoreChain
    simp only [beq_self_eq_true, ↓reduceIte, peelConstStores_mkChain g 8 ws, hlen, hgi, hlu]
  unfold mkConstStoreChain
  conv => lhs; unfold stmtBytes
  rw [show matchConstStoreChain L
      (.seq (.store (.op .add [.var .global g, .const 0#64]) (.const w))
        (mkConstStoreChain g 8 ws (.return (.const 0#64)))) =
      some (gi, poolOff, w :: ws, .return (.const 0#64)) from hm]
  simp only [List.length_cons, Nat.add_comm ws.length 1, Nat.add_sub_cancel_left,
    stmtBytesAux_skip_mkChain]

private theorem stmtStraightStepsAux_skip_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (ws : List (BitVec 64)) (tail : ProgHOL 64) :
    stmtStraightStepsAux L env nextSlot ws.length (mkConstStoreChain g off ws tail) =
      stmtStraightStepsAux L env nextSlot 0 tail := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    unfold mkConstStoreChain
    change stmtStraightStepsAux L env nextSlot ws.length (mkConstStoreChain g (off + 8) ws tail) = _
    exact ih (off + 8)

private theorem stmtStraightSteps_mkChain (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (gi poolOff : Nat) (w : BitVec 64) (ws : List (BitVec 64))
    (hlen : 64 ≤ 1 + ws.length)
    (hgi : L.globalIdx g = some gi)
    (hlu : L.lookupConstChain g (w :: ws) = some poolOff) :
    stmtStraightSteps L env nextSlot (mkConstStoreChain g 0 (w :: ws) (.return (.const 0#64))) =
      constStoreChainSteps poolOff (1 + ws.length) +
      stmtStraightStepsAux L env nextSlot 0 (.return (.const 0#64)) := by
  have hm : matchConstStoreChain L (mkConstStoreChain g 0 (w :: ws) (.return (.const 0#64))) =
      some (gi, poolOff, w :: ws, .return (.const 0#64)) := by
    unfold mkConstStoreChain matchConstStoreChain
    simp only [beq_self_eq_true, ↓reduceIte, peelConstStores_mkChain g 8 ws, hlen, hgi, hlu]
  unfold mkConstStoreChain
  conv => lhs; unfold stmtStraightSteps
  rw [show matchConstStoreChain L
      (.seq (.store (.op .add [.var .global g, .const 0#64]) (.const w))
        (mkConstStoreChain g 8 ws (.return (.const 0#64)))) =
      some (gi, poolOff, w :: ws, .return (.const 0#64)) from hm]
  simp only [List.length_cons, Nat.add_comm ws.length 1, Nat.add_sub_cancel_left,
    stmtStraightStepsAux_skip_mkChain]

/-! ## Decomposition of `guestShardAst24` around `guestFn_bls_consts_init` -/

private def guestShard24Pre : List (Decl (BitVec 64)) :=
  [ guestFn_bn254_parse_g1,
    guestFn_bn254_parse_g2,
    guestFn_bn254_g1_to_bytes,
    guestFn_bn254_g1_add,
    guestFn_bn254_g1_mul,
    guestFn_bn254_pairing_check,
    guestFn_pre_alt_bn128_add,
    guestFn_pre_alt_bn128_mul,
    guestFn_pre_alt_bn128_pairing_check,
    guestGlobal_bls_c ]

private def guestShard24Post : List (Decl (BitVec 64)) :=
  [ guestFn_bls_fp_is_zero,
    guestFn_bls_fp_eq,
    guestFn_bls_fp_lt_raw,
    guestFn_bls_fp_add_raw,
    guestFn_bls_fp_sub_raw,
    guestFn_bls_fp_add,
    guestFn_bls_fp_sub,
    guestFn_bls_fp_neg,
    guestFn_bls_fp_dbl ]

private theorem guestShardAst24_split :
    guestShardAst24 = guestShard24Pre ++ [guestFn_bls_consts_init] ++ guestShard24Post := rfl

private def blsCName : MlS := MlString.implode [98#8, 108#8, 115#8, 95#8, 99#8]
private def blsInitName : MlS :=
  MlString.implode [98#8, 108#8, 115#8, 95#8, 99#8, 111#8, 110#8, 115#8, 116#8, 115#8, 95#8, 105#8, 110#8, 105#8, 116#8]
private def allocName : MlS := MlString.implode [97#8, 108#8, 108#8, 111#8, 99#8]

private def blsCWords : List (BitVec 64) :=
  match guestRawConstChains24 with
  | [(_, ws)] => ws
  | _ => []

private def blsCHead : BitVec 64 := 8505329371266088957#64
private def blsCTail : List (BitVec 64) := blsCWords.tail

private theorem blsCTail_len : blsCTail.length = 891 := rfl

private def blsInitIte : ProgHOL 64 :=
  .ite (.cmp .notEqual (.var .global blsCName) (.const 0#64)) (.return (.const 0#64)) .skip

private def blsInitCall : ProgHOL 64 :=
  .call (some (some (.global, blsCName), none)) allocName [.const 7136#64]

private def blsInitChain : ProgHOL 64 :=
  mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))

private def blsInitBodyHOL : ProgHOL 64 :=
  .seq blsInitIte (.seq blsInitCall blsInitChain)

private def blsInitFnHOL : FunDeclHOL 64 :=
  { name := blsInitName
    inline := false
    exported := false
    params := []
    body := blsInitBodyHOL
    returnShape := .one }

private def mkConstStoreChainRaw (s : String) (off : Nat) : List (BitVec 64) → Prog (BitVec 64) → Prog (BitVec 64)
  | [], tail => tail
  | w :: ws, tail =>
      Prog.seq (Prog.store (Exp.op BinOp.add [Exp.var VarKind.global s, Exp.const (BitVec.ofNat 64 off)]) (Exp.const w))
        (mkConstStoreChainRaw s (off + 8) ws tail)

private theorem progToHOL_mkRawChain (s : String) (g : MlS) (hs : ofString s = g)
    (off : Nat) (ws : List (BitVec 64)) (tail : Prog (BitVec 64)) :
    progToHOL (mkConstStoreChainRaw s off ws tail) =
      mkConstStoreChain g off ws (progToHOL tail) := by
  induction ws generalizing off with
  | nil => rfl
  | cons w ws ih =>
    simp only [mkConstStoreChainRaw, mkConstStoreChain, progToHOL, expToHOL,
      List.map_cons, List.map_nil, hs, ih (off + 8)]

private def blsInitFunRaw : FunDecl (BitVec 64) :=
  { name := "bls_consts_init"
    inline := false
    exported := false
    params := []
    body :=
      Prog.seq
        (Prog.ite (Exp.cmp Cmp.notEqual (Exp.var VarKind.global "bls_c") (Exp.const 0#64))
          (Prog.return (Exp.const 0#64)) Prog.skip)
        (Prog.seq
          (Prog.call (some ((some (VarKind.global, "bls_c")), none)) "alloc" [Exp.const 7136#64])
          (mkConstStoreChainRaw "bls_c" 0 (blsCHead :: blsCTail) (Prog.return (Exp.const 0#64))))
    returnShape := Shape.one }

private theorem guestFn_bls_consts_init_eq :
    guestFn_bls_consts_init = Decl.function blsInitFunRaw := rfl

private theorem declToHOL_blsInit : declToHOL guestFn_bls_consts_init = .function blsInitFnHOL := by
  rw [guestFn_bls_consts_init_eq]
  have h1 : ofString "bls_c" = blsCName := by decide_cbv
  have h2 : ofString "bls_consts_init" = blsInitName := by decide_cbv
  have h3 : ofString "alloc" = allocName := by decide_cbv
  unfold declToHOL funDeclToHOL blsInitFunRaw blsInitFnHOL blsInitBodyHOL blsInitChain
    blsInitIte blsInitCall
  simp only [progToHOL, progToHOL_mkRawChain "bls_c" blsCName h1, expToHOL, shapeToHOL,
    List.map_cons, List.map_nil, h1, h2, h3]
  rfl

private theorem blsC_globalIdx_L0 : guestLayoutL0.globalIdx blsCName = some 48 := by
  decide_cbv

private theorem blsC_globalIdx_L : guestLayout.globalIdx blsCName = some 48 := by
  decide_cbv

private theorem blsC_lookupChain_L0 :
    guestLayoutL0.lookupConstChain blsCName (blsCHead :: blsCTail) = some 2048 := by
  rw [cbv_guestLayoutL0_lookupConstChain]
  have h1 : (MlString.implode [122#8, 101#8, 114#8, 111#8, 95#8, 104#8, 97#8, 115#8, 104#8, 101#8, 115#8] == blsCName) = false := by
    decide
  change (match guestConstChainsLit.find? (fun e => e.1 == blsCName) with
    | some (_, byteOff, ws') => if ws' == blsCHead :: blsCTail then some byteOff else none
    | none => none) = some 2048
  have hfind : guestConstChainsLit.find? (fun e => e.1 == blsCName) =
      some (blsCName, 2048, blsCHead :: blsCTail) := by
    unfold guestConstChainsLit
    simp only [List.find?_cons, h1]
    rfl
  rw [hfind]
  simp only [beq_self_eq_true, ↓reduceIte]

private theorem blsC_lookupChain_L :
    guestLayout.lookupConstChain blsCName (blsCHead :: blsCTail) = some 2048 := by
  simpa [ProgLayout.lookupConstChain, guestLayout, guestLayoutL0] using blsC_lookupChain_L0

private theorem blsInit_countFrameWords : countFrameWords 0 blsInitBodyHOL = 0 := by
  unfold blsInitBodyHOL blsInitChain
  change max (countFrameWords 0 blsInitIte)
    (max (countFrameWords 0 blsInitCall)
      (countFrameWords 0 (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) = 0
  rw [countFrameWords_mkChain_ret0]
  rfl

private theorem blsInit_canFastLeaf : canFastLeaf [] blsInitBodyHOL = false := by
  unfold canFastLeaf
  rw [blsInit_countFrameWords]
  rfl

private theorem blsInit_extractChains :
    extractStmtConstChains blsInitBodyHOL = [(blsCName, blsCHead :: blsCTail)] := by
  unfold blsInitBodyHOL blsInitChain
  have h1 : extractStmtConstChains (.seq blsInitIte
      (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) =
      extractStmtConstChains blsInitIte ++
      extractStmtConstChains (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) := by
    conv => lhs; unfold extractStmtConstChains
    rfl
  have h2 : extractStmtConstChains (.seq blsInitCall
      (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) =
      extractStmtConstChains blsInitCall ++
      extractStmtConstChains (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))) := by
    conv => lhs; unfold extractStmtConstChains
    rfl
  have hite : extractStmtConstChains blsInitIte = [] := by decide_cbv
  have hcall : extractStmtConstChains blsInitCall = [] := by decide_cbv
  rw [h1, h2, hite, hcall, extractStmtConstChains_mkChain blsCName blsCHead blsCTail (by rw [blsCTail_len]; omega)]
  rfl

private theorem blsInit_bodyBytes_L0 : fnBodyBytes guestLayoutL0 [] blsInitBodyHOL = 7320 := by
  rw [cbv_fnBodyBytes, blsInit_canFastLeaf]
  unfold blsInitBodyHOL blsInitChain
  have h1 : stmtBytes guestLayoutL0 (initParamEnv []) 0
      (.seq blsInitIte (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) =
      stmtBytes guestLayoutL0 (initParamEnv []) 0 blsInitIte +
      stmtBytes guestLayoutL0 (initParamEnv []) 0
        (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) := rfl
  have h2 : stmtBytes guestLayoutL0 (initParamEnv []) 0
      (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) =
      stmtBytes guestLayoutL0 (initParamEnv []) 0 blsInitCall +
      stmtBytes guestLayoutL0 (initParamEnv []) 0
        (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))) := rfl
  rw [h1, h2, stmtBytes_mkChain guestLayoutL0 (initParamEnv []) 0 blsCName 48 2048 blsCHead blsCTail
    (by rw [blsCTail_len]; omega) blsC_globalIdx_L0 blsC_lookupChain_L0, blsCTail_len]
  decide_cbv

private theorem blsInit_bodyBytes_L : fnBodyBytes guestLayout [] blsInitBodyHOL = 7320 := by
  rw [cbv_fnBodyBytes, blsInit_canFastLeaf]
  unfold blsInitBodyHOL blsInitChain
  have h1 : stmtBytes guestLayout (initParamEnv []) 0
      (.seq blsInitIte (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) =
      stmtBytes guestLayout (initParamEnv []) 0 blsInitIte +
      stmtBytes guestLayout (initParamEnv []) 0
        (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) := rfl
  have h2 : stmtBytes guestLayout (initParamEnv []) 0
      (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) =
      stmtBytes guestLayout (initParamEnv []) 0 blsInitCall +
      stmtBytes guestLayout (initParamEnv []) 0
        (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))) := rfl
  rw [h1, h2, stmtBytes_mkChain guestLayout (initParamEnv []) 0 blsCName 48 2048 blsCHead blsCTail
    (by rw [blsCTail_len]; omega) blsC_globalIdx_L blsC_lookupChain_L, blsCTail_len]
  decide_cbv

private theorem blsInit_bodySteps_L : fnBodySteps guestLayout [] blsInitBodyHOL ≤ guestM - 10 := by
  rw [cbv_fnBodySteps, blsInit_canFastLeaf]
  unfold blsInitBodyHOL blsInitChain
  have h1 : stmtStraightSteps guestLayout (initParamEnv []) 0
      (.seq blsInitIte (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) =
      stmtStraightSteps guestLayout (initParamEnv []) 0 blsInitIte +
      stmtStraightSteps guestLayout (initParamEnv []) 0
        (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) := rfl
  have h2 : stmtStraightSteps guestLayout (initParamEnv []) 0
      (.seq blsInitCall (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64)))) =
      stmtStraightSteps guestLayout (initParamEnv []) 0 blsInitCall +
      stmtStraightSteps guestLayout (initParamEnv []) 0
        (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))) := rfl
  rw [h1, h2, stmtStraightSteps_mkChain guestLayout (initParamEnv []) 0 blsCName 48 2048 blsCHead blsCTail
    (by rw [blsCTail_len]; omega) blsC_globalIdx_L blsC_lookupChain_L, blsCTail_len]
  decide_cbv

private theorem blsInit_fnCheck : fnCheck guestLayout guestBudget guestM blsInitFnHOL = true := by
  have hwf : stmtWf guestLayout (initParamEnv []) 0 false blsInitBodyHOL = true := by
    unfold blsInitBodyHOL blsInitChain
    change (stmtWf guestLayout (initParamEnv []) 0 false blsInitIte &&
      (stmtWf guestLayout (initParamEnv []) 0 false blsInitCall &&
        stmtWf guestLayout (initParamEnv []) 0 false
          (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) = true
    rw [stmtWf_mkChain guestLayout (initParamEnv []) 0 false blsCName
      (by rw [blsC_globalIdx_L]; rfl)]
    decide_cbv
  have hwh : stmtMaxWhileTickSteps guestLayout (initParamEnv []) 0 blsInitBodyHOL = 0 := by
    unfold blsInitBodyHOL blsInitChain
    change max (stmtMaxWhileTickSteps guestLayout (initParamEnv []) 0 blsInitIte)
      (max (stmtMaxWhileTickSteps guestLayout (initParamEnv []) 0 blsInitCall)
        (stmtMaxWhileTickSteps guestLayout (initParamEnv []) 0
          (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) = 0
    rw [stmtMaxWhileTickSteps_mkChain]
    rfl
  have hbud : 4 ≤ guestBudget blsInitName := by decide_cbv
  have hst : stmtStackOk guestLayout guestBudget (initParamEnv []) (guestBudget blsInitName - (2 + 0)) blsInitBodyHOL = true := by
    unfold blsInitBodyHOL blsInitChain
    change (stmtStackOk guestLayout guestBudget (initParamEnv []) (guestBudget blsInitName - (2 + 0)) blsInitIte &&
      (stmtStackOk guestLayout guestBudget (initParamEnv []) (guestBudget blsInitName - (2 + 0)) blsInitCall &&
        stmtStackOk guestLayout guestBudget (initParamEnv []) (guestBudget blsInitName - (2 + 0))
          (mkConstStoreChain blsCName 0 (blsCHead :: blsCTail) (.return (.const 0#64))))) = true
    rw [stmtStackOk_mkChain guestLayout guestBudget (initParamEnv []) (guestBudget blsInitName - (2 + 0))
      (by omega) blsCName]
    decide_cbv
  have hsteps : 10 + fnBodySteps guestLayout [] blsInitBodyHOL ≤ guestM := by
    have := blsInit_bodySteps_L
    unfold guestM at this ⊢; omega
  unfold fnCheck
  simp only [blsInitFnHOL, blsInit_countFrameWords, blsInit_bodyBytes_L, hwf, hwh, hst,
    List.all_nil, isFlatShape, paramsWords, shapeWords, List.map_nil, List.sum_nil,
    Bool.true_and, Bool.and_true, Bool.and_eq_true]
  exact ⟨⟨⟨⟨⟨⟨by decide, by decide⟩, by decide⟩, by decide⟩,
    decide_eq_true hsteps⟩, by decide⟩, decide_eq_true (by omega)⟩

/-! ## Public shard 24 theorems -/

theorem guestShard24_kind :
    (guestShardAst24.map declToHOL).all declKindOk = true := by
  rw [guestShardAst24_split]
  simp only [List.map_append, List.map_cons, List.map_nil, declToHOL_blsInit,
    List.all_append, List.all_cons, List.all_nil, declKindOk, Bool.and_true]
  have hpre : (guestShard24Pre.map declToHOL).all declKindOk = true := by decide_cbv
  have hpost : (guestShard24Post.map declToHOL).all declKindOk = true := by decide_cbv
  simp only [hpre, hpost, Bool.and_self]

theorem guestShard24_dummyMetas :
    extractDummyMetas (guestShardAst24.map declToHOL) = guestDummyMetas24 := by
  rw [guestShardAst24_split]
  simp only [List.map_append, List.map_cons, List.map_nil, declToHOL_blsInit, extractDummyMetas_append]
  have hpre : extractDummyMetas (guestShard24Pre.map declToHOL) = guestDummyMetas24.take 9 := by
    conv => lhs; cbv
    rfl
  have hpost : extractDummyMetas (guestShard24Post.map declToHOL) = guestDummyMetas24.drop 10 := by
    conv => lhs; cbv
    rfl
  have hmid : extractDummyMetas [.function blsInitFnHOL] = [guestDummyMetas24[9]] := by
    unfold extractDummyMetas extractFunctions
    simp only [List.map_cons, blsInitFnHOL, blsInit_countFrameWords]
    rfl
  rw [hpre, hmid, hpost]
  rfl

theorem guestShard24_constChains :
    extractRawConstChains (guestShardAst24.map declToHOL) = guestRawConstChains24 := by
  rw [guestShardAst24_split]
  simp only [List.map_append, List.map_cons, List.map_nil, declToHOL_blsInit, extractRawConstChains_append]
  have hpre : extractRawConstChains (guestShard24Pre.map declToHOL) = [] := by
    conv => lhs; cbv
  have hpost : extractRawConstChains (guestShard24Post.map declToHOL) = [] := by
    conv => lhs; cbv
  have hmid : extractRawConstChains [.function blsInitFnHOL] = [(blsCName, blsCHead :: blsCTail)] := by
    simp only [extractRawConstChains, blsInitFnHOL, blsInit_extractChains, List.append_nil]
  rw [hpre, hmid, hpost]
  rfl

theorem guestShard24_assignPcs :
    assignPcsPublic guestLayoutL0 2147968540 (extractFunctions (guestShardAst24.map declToHOL)) = guestFinalMetas24 := by
  rw [guestShardAst24_split]
  simp only [List.map_append, List.map_cons, List.map_nil, declToHOL_blsInit, extractFunctions_append]
  have hpre : assignPcsPublic guestLayoutL0 2147968540 (extractFunctions (guestShard24Pre.map declToHOL)) =
      guestFinalMetas24.take 9 := by
    conv => lhs; cbv
    rfl
  have hnextPre : nextPcAfter guestLayoutL0 2147968540 (extractFunctions (guestShard24Pre.map declToHOL)) = 2147981140 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ hpre).trans (by decide)
  have hpost : assignPcsPublic guestLayoutL0 2147988496 (extractFunctions (guestShard24Post.map declToHOL)) =
      guestFinalMetas24.drop 10 := by
    conv => lhs; cbv
    rfl
  rw [List.append_assoc, assignPcsPublic_append, hpre, hnextPre, assignPcsPublic_append]
  have hmid : assignPcsPublic guestLayoutL0 2147981140 (extractFunctions [.function blsInitFnHOL]) =
      [guestFinalMetas24[9]] := by
    unfold extractFunctions assignPcsPublic
    simp only [blsInitFnHOL, blsInit_countFrameWords, blsInit_bodyBytes_L0]
    rfl
  have hnextMid : nextPcAfter guestLayoutL0 2147981140 (extractFunctions [.function blsInitFnHOL]) = 2147988496 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ hmid).trans (by decide)
  rw [hmid, hnextMid, hpost]
  rfl

theorem guestShard24_fnCheck :
    (guestShardAst24.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  rw [guestShardAst24_split]
  simp only [List.map_append, List.map_cons, List.map_nil, declToHOL_blsInit,
    List.all_append, List.all_cons, List.all_nil, blsInit_fnCheck, Bool.and_true]
  have hpre : (guestShard24Pre.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
    decide_cbv
  have hpost : (guestShard24Post.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
    decide_cbv
  simp only [hpre, hpost, Bool.and_self]

end InitECandidate.Solver.PanDirect
