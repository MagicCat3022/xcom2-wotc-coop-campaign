// One server runs at a time: once one player is connected, the hosting dialog's "Invite a Steam friend" is off. A
// switch to Steam sockets would drop the players who joined by address ('AddressBusy'), and the game's Steam lobby
// holds one friend ('SteamFull').
// Break: CoopMenu.SteamButtonState counts players from 2 (PlayerCount > 1): one address guest is dropped by a switch.
class CoopTest_SteamButtonOneServer extends CoopScriptTest;

function Run()
{
	ExpectStr("a server for direct IP, one player connected",
		string(class'CoopMenu'.static.SteamButtonState(true, false, false, 1)), "AddressBusy");
	ExpectStr("a server over Steam sockets, one friend connected",
		string(class'CoopMenu'.static.SteamButtonState(true, false, true, 1)), "SteamFull");
}
