import InitECandidate.Solver.SortAddr.Hit
import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.MemSafe.Bn.Code

/-!
# `merkleize(p, n, limit, out)` writes its output

Both returns of `merkleize` come right after `memcpy(out, …, 32)`, and `out` is never assigned, so a returning call
hit `out` (`SortAddr.memcpy_spec`): `mk_spec`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Ssz
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def v (s : String) : ExpHOL 64 := lv (nm s)
private def cl (f : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm f) args

def mkInner : ProgHOL 64 :=
  .seq (cl "sha256_pair" [.op .add [v "buf", .panop .mul [v "j", cw 64]],
      .op .add [v "buf", .panop .mul [v "j", cw 64], cw 32], .op .add [v "buf", .panop .mul [v "j", cw 32]]])
    (.assign .local (nm "j") (.op .add [v "j", cw 1]))

def mkOuter : ProgHOL 64 :=
  .dec (nm "half") .one (.shift .lsr (v "cur") (cw 1))
    (.dec (nm "j") .one (cw 0)
      (.seq (.while (.cmp .less (v "j") (v "half")) mkInner) (.assign .local (nm "cur") (v "half"))))

def mkPad : ProgHOL 64 :=
  .seq (cl "sha256_pair" [v "buf", .op .add [.var .global (nm "zero_hashes"), .panop .mul [v "d", cw 32]], v "buf"])
    (.assign .local (nm "d") (.op .add [v "d", cw 1]))

def mkTail : ProgHOL 64 :=
  .seq (cl "memcpy" [v "out", v "buf", cw 32]) (.seq (cl "heap_release" [v "mark"]) (.return (cw 0)))

def mkRest : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.dec (nm "size") .one (.shift .lsl (cw 1) (v "dn"))
      (.decCall (nm "buf") .one (nm "alloc") [.panop .mul [v "size", cw 32]]
        (.seq (cl "memcpy" [v "buf", v "p", .panop .mul [v "n", cw 32]])
          (.seq (cl "memzero" [.op .add [v "buf", .panop .mul [v "n", cw 32]],
              .panop .mul [.op .sub [v "size", v "n"], cw 32]])
            (.dec (nm "cur") .one (v "size")
              (.seq (.while (.cmp .less (cw 1) (v "cur")) mkOuter)
                (.dec (nm "d") .one (v "dn")
                  (.seq (.while (.cmp .less (v "d") (v "target")) mkPad) mkTail))))))))

def mkBody : ProgHOL 64 :=
  .decCall (nm "dl") .one (nm "ceil_log2") [v "limit"]
    (.decCall (nm "dn") .one (nm "ceil_log2") [v "n"]
      (.decCall (nm "target") .one (nm "max") [v "dl", v "dn"]
        (.seq (.ite (.cmp .equal (v "n") (cw 0))
            (.seq (cl "memcpy" [v "out", .op .add [.var .global (nm "zero_hashes"), .panop .mul [v "target", cw 32]], cw 32])
              (.return (cw 0)))
            .skip)
          mkRest)))

theorem code_mk : guestCode (nm "merkleize") =
    some ([(nm "p", .one), (nm "n", .one), (nm "limit", .one), (nm "out", .one)], mkBody, .one) := by
  have hm : Guest.Software.guestFn_merkleize ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 186) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

section
variable {σ : Type} (O : BitVec 64)

def LO (t : PanSemStateFiniteExact 64 σ) : Prop := t.locals.lookup (nm "out") = some (.val (.word O))

def QO (r : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  (r = none → LO O t) ∧ (∀ w, r = some (.returned w) → Hit guestCtx.memaddrs O) ∧
    r ≠ some .continue ∧ r ≠ some .break

variable {O}

theorem qo_none {t : PanSemStateFiniteExact 64 σ} (h : LO O t) : QO O none t :=
  ⟨fun _ => h, fun _ h => (by cases h), fun h => (by cases h), fun h => (by cases h)⟩

theorem qo_res {r : Option (PanSemResultExact 64)} {t : PanSemStateFiniteExact 64 σ} {x : MlS}
    {o : Option (ValueHOL 64)} (hx : x ≠ nm "out") (h : QO O r t) :
    QO O r { t with locals := t.locals.resVarEq (x, o) } := by
  refine ⟨fun hr => ?_, h.2.1, h.2.2⟩
  have := h.1 hr
  show (t.locals.resVarEq (x, o)).lookup (nm "out") = _
  rw [lookup_resVarEq_ne _ _ hx]; exact this

theorem q_call {f : MlS} {args : List (ExpHOL 64)} :
    Hoare σ guestCtx (LO O) (.call (some (none, none)) f args) (QO O) :=
  hoare_callD (funSpec_true f) fun _ _ h _ _ _ _ _ _ _ => qo_none h

theorem q_assign {x : MlS} {e : ExpHOL 64} (hx : x ≠ nm "out") :
    Hoare σ guestCtx (LO O) (.assign .local x e) (QO O) :=
  hoare_assign fun t _ h w _ _ => qo_none (show (setVarHOLFinite x w t).locals.lookup _ = _ by
    rw [lk_set_ne _ _ hx]; exact h)

theorem q_seq {a b : ProgHOL 64} (ha : Hoare σ guestCtx (LO O) a (QO O)) (hb : Hoare σ guestCtx (LO O) b (QO O)) :
    Hoare σ guestCtx (LO O) (.seq a b) (QO O) :=
  hoare_seq ha (fun _ _ _ _ _ h => h) (hoare_pre hb fun _ _ h => h.1 rfl)

theorem q_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} (hx : x ≠ nm "out")
    (hk : Hoare σ guestCtx (LO O) k (QO O)) : Hoare σ guestCtx (LO O) (.dec x sh e k) (QO O) := by
  refine hoare_dec fun s _ hs w _ _ => ?_
  refine hoare_conseq hk (fun t _ ht => ?_) (fun r t _ _ h => qo_res hx h)
  subst ht
  show (setVarHOLFinite x w s).locals.lookup _ = _
  rw [lk_set_ne _ _ hx]; exact hs

theorem q_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hx : x ≠ nm "out") (hk : Hoare σ guestCtx (LO O) k (QO O)) :
    Hoare σ guestCtx (LO O) (.decCall x sh f args k) (QO O) := by
  refine hoare_decCall (funRet_true f) fun s _ hs _ _ w _ _ => ?_
  refine hoare_conseq hk (fun t _ ht => ?_) (fun r t _ _ h => qo_res hx h)
  show t.locals.lookup _ = _
  rw [ht, lookup_update_ne _ _ hx]; exact hs

theorem q_while {c : ExpHOL 64} {b : ProgHOL 64} (hb : Hoare σ guestCtx (LO O) b (QO O)) :
    Hoare σ guestCtx (LO O) (.while c b) (QO O) := by
  refine hoare_while (fun s h => h) ?_ (fun s _ h _ => qo_none h)
  refine hoare_conseq hb (fun _ _ h => h.1) (fun r t _ _ h => ⟨h.1, fun hc => absurd hc h.2.2.1,
    fun hb' => absurd hb' h.2.2.2, fun w hw => ?_⟩)
  subst hw
  exact ⟨fun h' => (by cases h'), h.2.1, h.2.2⟩

theorem q_ite {c : ExpHOL 64} {a b : ProgHOL 64} (ha : Hoare σ guestCtx (LO O) a (QO O))
    (hb : Hoare σ guestCtx (LO O) b (QO O)) : Hoare σ guestCtx (LO O) (.ite c a b) (QO O) :=
  hoare_ite (hoare_pre ha fun _ _ h => h.1) (hoare_pre hb fun _ _ h => h.1)

theorem q_skip : Hoare σ guestCtx (LO O) .skip (QO O) := hoare_skip fun _ _ h => qo_none h

/-- `memcpy(out, src, 32)` then the rest `k`, which may return once `out` was hit. -/
theorem q_memcpy {src : ExpHOL 64} {k : ProgHOL 64}
    (hk : Hoare σ guestCtx (fun t => LO O t ∧ Hit guestCtx.memaddrs O) k (QO O)) :
    Hoare σ guestCtx (LO O) (.seq (cl "memcpy" [v "out", src, cw 32]) k) (QO O) := by
  refine hoare_seq (R := fun r t => r = none ∧ LO O t ∧ Hit guestCtx.memaddrs O) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre hk fun _ _ h => h.2)
  refine hoare_callD (SortAddr.memcpy_spec guestCtx_code) fun s _ hs vs hvs _ w _ hR _ => ?_
  obtain ⟨va, vb, vc, rfl, ha, -, hc⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' hvs
  unfold v at ha
  rw [ev_lv, hs] at ha
  rw [ev_cw] at hc
  cases ha; cases hc
  exact ⟨rfl, hs, hR w rfl O (BitVec.ofNat 64 32) rfl rfl (by decide)⟩

theorem q_ret_hit {e : ExpHOL 64} :
    Hoare σ guestCtx (fun t => LO O t ∧ Hit guestCtx.memaddrs O) (.return e) (QO O) :=
  hoare_return fun _ _ h _ _ => ⟨fun h' => (by cases h'), fun _ _ => h.2, fun h' => (by cases h'),
    fun h' => (by cases h')⟩

theorem q_body : Hoare σ guestCtx (LO O) mkBody (QO O) := by
  unfold mkBody mkRest mkTail mkOuter mkInner mkPad
  refine q_decCall (by decide) (q_decCall (by decide) (q_decCall (by decide) (q_seq ?_ ?_)))
  · exact q_ite (q_memcpy q_ret_hit) q_skip
  refine q_decCall (by decide) (q_dec (by decide) (q_decCall (by decide) (q_seq q_call (q_seq q_call
    (q_dec (by decide) (q_seq (q_while ?_) (q_dec (by decide) (q_seq (q_while ?_) ?_))))))))
  · exact q_dec (by decide) (q_dec (by decide) (q_seq (q_while (q_seq q_call (q_assign (by decide))))
      (q_assign (by decide))))
  · exact q_seq q_call (q_assign (by decide))
  · refine q_memcpy ?_
    refine hoare_seq (R := fun r t => r = none ∧ LO O t ∧ Hit guestCtx.memaddrs O) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre q_ret_hit fun _ _ h => h.2)
    exact hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => ⟨rfl, h⟩

end

/-- **A returning `merkleize` call hit its output address.** -/
theorem mk_spec {σ : Type} : FunSpec σ guestCtx (nm "merkleize") (fun vs _ r _ => ∀ w, r = .returned w →
    ∀ O : BitVec 64, vs[3]? = some (.val (.word O)) → Hit guestCtx.memaddrs O) := by
  intro vs body callee rs hl s hs hloc r hr w hw O hO
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, -, -, hd⟩ :=
    MemSafe.Bn.lookupCode_four code_mk (by decide) hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hO
  subst hO
  have hL : LO O s := by unfold LO; rw [hloc]; exact hd
  have := q_body (σ := σ) s hs hL (by rw [hr, hw]; trivial)
  rw [hr, hw] at this
  exact this.2.1 w rfl

#print axioms mk_spec

end InitECandidate.Solver.Ssz
