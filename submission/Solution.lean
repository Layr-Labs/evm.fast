import InitE
import InitECandidate.Solver.PanDirect.GuestInstance

namespace InitE.Challenge
open Flapjack

/-- The direct-ROM submission compiled from `Guest.Software.guestAst` via `PanDirect`,
claimed at a finite step bound (`bootSteps + 7058 * bMain`). -/
def submission : InitE.Submission :=
  InitECandidate.Solver.PanDirect.guestSubmission

/-- The certified step bound. -/
def claimedScore : InitE.NatE := .finite 2301624508921080935740443364

theorem certificate : InitE.Certificate submission claimedScore :=
  InitECandidate.Solver.PanDirect.guest_certificate

end InitE.Challenge
