// A player who joins or comes back can already be loading the Avenger in the first roster that lists it: the host sends
// the campaign at once to a lone join (CoopLink.ScheduleJoinSend), and the guest starts its load before the host's next
// tick. Guest Bob reads "Cat joined the campaign" from a roster that lists Cat as loading, and "Cat is back" when Cat
// left and loads again. The host holds the toast of a new player who loads until its name comes, then shows it. A
// player who was already in, or one the mission waits for, loads a map with no toast (run
// 20261208-173644-test_guestrestart_displaced-hq2qp28q: no machine said that player 3 joined).
// Break: CoopRoster.Apply stores a new player's loading state with no toast, or toasts the map load of a player who was
// already in or whom the mission waits for.
class CoopTest_JoinToastWhileLoading extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 43200;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	ResetRoster();
	Receive("1:0:Ann|1:0:Bob|0:0:|0:0:");
	class'CoopRoster'.default.Toasts.Length = 0;

	Receive("1:0:Ann|1:0:Bob|4:0:Cat|0:0:");
	ExpectStr("the toast of a player who joins while loading", Toasts(), "Cat joined the campaign");
	ExpectInt("Cat's state", class'CoopRoster'.static.StateOf(2), class'CoopRoster'.const.PS_LOADING);
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Bob|1:0:Cat|0:0:");
	Receive("1:0:Ann|1:0:Bob|4:0:Cat|0:0:");
	Receive("1:0:Ann|1:0:Bob|1:0:Cat|0:0:");
	ExpectStr("the toasts of map loads of a player who was in", Toasts(), "");
	Receive("1:0:Ann|1:0:Bob|3:0:Cat|0:0:");
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Bob|4:0:Cat|0:0:");
	ExpectStr("the toast of a player who comes back while loading", Toasts(), "Cat is back");
	class'CoopRoster'.default.Toasts.Length = 0;
	Receive("1:0:Ann|1:0:Bob|2:1:Cat|0:0:");
	Receive("1:0:Ann|1:0:Bob|4:1:Cat|0:0:");
	ExpectStr("the toasts of a player the mission waits for", Toasts(), "");

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.LocalSlotOverride = 0;
	ResetRoster();
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerStates[0] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.static.Apply(Ints(1, 1, 4, 0), Ints(0, 0, 0, 0));
	ExpectStr("the host's toasts before the new player's name", Toasts(), "");
	class'CoopRoster'.default.PlayerNames[2] = "Cat";
	class'CoopRoster'.static.Apply(Ints(1, 1, 4, 0), Ints(0, 0, 0, 0));
	ExpectStr("the host's toast of a player who joins while loading", Toasts(), "Cat joined the campaign");

	class'CoopRole'.default.LocalSlotOverride = -1;
	ResetRoster();
	class'CoopRoster'.default.WaitedFor.Length = 0;
	class'CoopMissionLoading'.default.bTestClock = false;
}

// No player is known, nobody's join toast waits for a name, and no toast is queued.
static function ResetRoster()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.JoinSeenAt.Length = 0;
	class'CoopRoster'.default.Toasts.Length = 0;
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
