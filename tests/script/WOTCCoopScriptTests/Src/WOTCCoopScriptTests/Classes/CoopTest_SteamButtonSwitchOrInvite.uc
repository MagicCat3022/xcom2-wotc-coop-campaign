// With nobody connected, the hosting dialog's "Invite a Steam friend" moves a server for direct IP to Steam sockets
// ('Switch'), and over Steam sockets it opens Steam's invite window again ('Invite').
// Break: CoopMenu.SteamButtonState returns 'Switch' for a Steam server: the click ends the session the friend was
// invited to and starts a new one.
class CoopTest_SteamButtonSwitchOrInvite extends CoopScriptTest;

function Run()
{
	ExpectStr("a server for direct IP, nobody connected",
		string(class'CoopMenu'.static.SteamButtonState(true, false, false, 0)), "Switch");
	ExpectStr("a server over Steam sockets, nobody connected",
		string(class'CoopMenu'.static.SteamButtonState(true, false, true, 0)), "Invite");
}
