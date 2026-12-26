import InitECandidate.Solver.MemSafe.PtC.Eq15

/-!
# PtC: literal `cbd` evaluation shard 16
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem cbk_33 : cbd ptS33 = 31633608322082815531 := by
  rw [ptS33, cbd, cbk_34]

theorem cbk_32 : cbd ptS32 = 31633608404374285405 := by
  rw [ptS32, cbd, cbk_33, cbd_callD, tblVal_increment_nonce] <;> omega

theorem cbk_31 : cbd ptS31 = 31633608404374285405 := by
  rw [ptS31, cbd, cbk_32]

theorem cbk_30 : cbd ptS30 = 31633608404374285406 := by
  rw [ptS30, cbd, tblVal_min, cbk_31] <;> omega

theorem cbk_29 : cbd ptS29 = 31633608404374285406 := by
  rw [ptS29, cbd, cbk_30]

theorem cbk_28 : cbd ptS28 = 31633608404374285406 := by
  rw [ptS28, cbd, cbk_29]

theorem cbk_27 : cbd ptS27 = 31633608404374285406 := by
  rw [ptS27, cbd, cbk_28]

theorem cbk_26 : cbd ptS26 = 31633608404374285424 := by
  rw [ptS26, cbd, tblVal_fee_mul, cbk_27] <;> omega

theorem cbk_25 : cbd ptS25 = 2115460371850646 := by
  rw [ptS25, cbd, cbk_222]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_24 : cbd ptS24 = 31633608404374285424 := by
  rw [ptS24, cbd, cbk_26]

theorem cbk_23 : cbd ptS23 = 31635723864746136070 := by
  rw [ptS23, cbd, cbk_25, cbk_24] <;> omega

theorem cbk_22 : cbd ptS22 = 31635723864746136070 := by
  rw [ptS22, cbd, cbk_23]

end InitECandidate.Solver.MemSafe.PtC
