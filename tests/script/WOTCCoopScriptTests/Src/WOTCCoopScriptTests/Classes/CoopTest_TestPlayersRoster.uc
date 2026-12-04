// The gallery's pretend players (@galleryplayers N, CoopRoster.TestPlayers): the host's roster shows N players, the free
// slots from 2 on as connected with a name and an activity. The state is set before Apply reads it, so no "joined"
// toast shows; a slot with a real connection is left alone; lowering N clears only the pretend slots, without a toast.
// Break: ApplyTestPlayers draws a pretend player over a real one or leaves the state for Apply to announce; SetTestPlayers
// clears a real player's name or keeps a pretend one.
class CoopTest_TestPlayersRoster extends CoopScriptTest;

function Run()
{
	local array<int> States;

	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 43200;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ConnectedSlots.AddItem(1);
	class'CoopRoster'.default.PlayerNames.Length = 4;
	class'CoopRoster'.default.PlayerStates = Ints(1, 1, 0, 0);
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.TestPlayers = 4;
	class'CoopActivity'.default.SlotText.Length = 0;

	States = Ints(1, 1, 0, 0);
	class'CoopRoster'.static.ApplyTestPlayers(States);
	ExpectInts("states with four players", States, Ints(1, 1, 1, 1));
	ExpectInts("states Apply reads, set before it", class'CoopRoster'.default.PlayerStates, Ints(1, 1, 1, 1));
	ExpectStr("name of slot 2", class'CoopRoster'.default.PlayerNames[2], "Cleo");
	ExpectStr("name of slot 3", class'CoopRoster'.default.PlayerNames[3], "Dan");
	ExpectStr("activity of slot 2", class'CoopActivity'.static.TextOf(2), "In the Armory");
	ExpectStr("activity of slot 3", class'CoopActivity'.static.TextOf(3), "On the Geoscape");

	class'CoopRole'.default.ConnectedSlots.AddItem(2);
	class'CoopRoster'.default.PlayerNames[2] = "Eve";
	States = Ints(1, 1, 1, 0);
	class'CoopRoster'.static.ApplyTestPlayers(States);
	ExpectStr("a real player in slot 2 keeps the name", class'CoopRoster'.default.PlayerNames[2], "Eve");

	class'CoopRoster'.static.SetTestPlayers(2);
	ExpectStr("pretend slot 3 cleared", class'CoopRoster'.default.PlayerNames[3], "");
	ExpectInt("pretend slot 3 state", class'CoopRoster'.default.PlayerStates[3], class'CoopRoster'.const.PS_NONE);
	ExpectStr("the real player in slot 2 stays", class'CoopRoster'.default.PlayerNames[2], "Eve");
	ExpectStr("the real player in slot 1 stays", class'CoopRoster'.default.PlayerNames[1], "Bob");

	class'CoopRoster'.default.TestPlayers = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopActivity'.default.SlotText.Length = 0;
	class'CoopMissionLoading'.default.bTestClock = false;
}
