// A guest reads each entry of the host's roster whole: the player's state, whether the mission waits for that player,
// and a name that holds a colon. Bob's connection closed and the mission waits for him: the guest stores him as
// reconnecting with no toast, since the wait's box and the drop notes tell where he is.
// Break: CoopRoster.OnRemoteCommand reads the waited flag after the entry's last colon, or Apply ignores the flag.
class CoopTest_RosterWaitedFor extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;
	local array<byte> Params;

	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Cat";
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerStates[0] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.default.PlayerStates[2] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.default.Toasts.Length = 0;

	class'XComGameStateNetworkManager'.static.AddCommandParam_String("1:0:Ann|1:0:Cat|2:1:Bob :3|0:0:", Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopRoster", Params);
	ExpectStr("player 2's name", class'CoopRoster'.default.PlayerNames[2], "Bob :3");
	ExpectInt("player 2's state", class'CoopRoster'.static.StateOf(2), class'CoopRoster'.const.PS_RECONNECTING);
	ExpectStr("the toasts", Toasts(), "");

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.WaitedFor.Length = 0;
}
