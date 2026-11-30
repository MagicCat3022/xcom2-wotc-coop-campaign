// While a Steam session starts (the session, then its server 3 s later), the hosting dialog's "Invite a Steam friend"
// is off, so a second click does not start a second session.
// Break: CoopMenu.SteamButtonState ignores bStarting: with nobody connected the button reads 'Switch' again.
class CoopTest_SteamButtonStarting extends CoopScriptTest;

function Run()
{
	ExpectStr("a Steam session starting, nobody connected",
		string(class'CoopMenu'.static.SteamButtonState(true, true, false, 0)), "Starting");
}
