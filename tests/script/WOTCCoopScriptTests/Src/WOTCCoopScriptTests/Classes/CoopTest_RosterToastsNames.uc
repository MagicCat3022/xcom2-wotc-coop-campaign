// The roster's notices name players, not slots, in the game's words: a guest that joins reads "You joined Ann's
// campaign", a player that joins "Bob joined the campaign", one whose connection drops "Bob is rejoining" (no
// ellipsis), and one that leaves "Bob left the campaign".
// Break: CoopRoster.Apply's toasts name a slot ("joined as Player 3"), say "reconnecting...", or "left the game".
class CoopTest_RosterToastsNames extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.WaitedFor.Length = 0;
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Cat|1:0:Bob|0:0:");
	ExpectStr("the toasts of the join", Toasts(), "You joined Ann's campaign | Bob joined the campaign");
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Cat|2:0:Bob|0:0:");
	ExpectStr("the toast of a dropped connection", Toasts(), "Bob is rejoining");
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Cat|3:0:Bob|0:0:");
	ExpectStr("the toast of a player who left", Toasts(), "Bob left the campaign");

	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
}

// The host's "CoopRoster" command with these entries (state:waited:name per slot).
function Receive(string Entries)
{
	local CoopRoster Roster;
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Entries, Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopRoster", Params);
}
