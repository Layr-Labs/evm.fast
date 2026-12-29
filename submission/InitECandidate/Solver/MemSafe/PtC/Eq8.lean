import InitECandidate.Solver.MemSafe.PtC.Eq7

/-!
# PtC: literal `cbd` evaluation shard 8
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

theorem cbk_129 : cbd ptS129 = 1255040149070744629 := by
  rw [ptS129, cbd, cbk_131, cbk_130] <;> omega

theorem cbk_128 : cbd ptS128 = 1255040149070744629 := by
  rw [ptS128, cbd, cbk_129]

theorem cbk_127 : cbd ptS127 = 59642228287 := by
  rw [ptS127]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_create_ether] <;> omega

theorem cbk_126 : cbd ptS126 = 1255040149070744629 := by
  rw [ptS126, cbd, cbk_128]

theorem cbk_125 : cbd ptS125 = 59642228287 := by
  rw [ptS125]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_create_ether] <;> omega

theorem cbk_124 : cbd ptS124 = 1255040208712972916 := by
  rw [ptS124, cbd, cbk_127, cbk_126] <;> omega

theorem cbk_123 : cbd ptS123 = 1255040268355201203 := by
  rw [ptS123, cbd, cbk_125, cbk_124] <;> omega

theorem cbk_122 : cbd ptS122 = 1255040268355201221 := by
  rw [ptS122, cbd, tblVal_fee_mul, cbk_123] <;> omega

theorem cbk_121 : cbd ptS121 = 1255040268355201222 := by
  rw [ptS121, cbd, tblVal_u256_sub, cbk_122] <;> omega

theorem cbk_120 : cbd ptS120 = 1255040268355201240 := by
  rw [ptS120, cbd, tblVal_fee_mul, cbk_121] <;> omega

theorem cbk_119 : cbd ptS119 = 1255040268355201240 := by
  rw [ptS119, cbd, cbk_120]

theorem cbk_118 : cbd ptS118 = 1255040268355201241 := by
  rw [ptS118, cbd, tblVal_max, cbk_119] <;> omega

end InitECandidate.Solver.MemSafe.PtC
