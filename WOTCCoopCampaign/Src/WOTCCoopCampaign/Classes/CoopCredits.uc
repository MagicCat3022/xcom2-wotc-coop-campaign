//---------------------------------------------------------------------------------------
//  FILE:    CoopCredits.uc
//  PURPOSE: The credits at the campaign's end (UICredits with m_bGameOver, opened by the end-game stats) leave for the
//           main menu with their Back button: UICredits.OnCancel runs ConsoleCommand("disconnect") on the running
//           Avenger. That map change waits for the world's pause first (CoopDeparture.Hold), as every other one from
//           the Avenger does: the guest of run 20261207-090321-test_finaltransfer[host]-0tsvzi9g crashed at
//           XCom2.exe+0x6d0695 with GWorld null, 0.04 s into the main menu's load after its credits' Back. The
//           credits the options screen opens (no game over) close as the game's do.
//---------------------------------------------------------------------------------------
class CoopCredits extends UICredits;

simulated function OnCancel()
{
	// CoopDeparture calls this again once the pause is over; a second press during the pause waits with the first
	if (m_bGameOver && class'CoopDeparture'.static.Hold("the main menu (the credits' Back button)", nameof(OnCancel), self))
	{
		return;
	}
	super.OnCancel();
}
