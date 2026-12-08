// The turn counter's line under the label says who watches: in this player's turn the connected others by name ("Bob
// watches", "Bob, Cy watch", three or more counted), in another player's turn "You watch", in a running shared turn
// "Players not ready" while nobody acts (CoopSharedTurn.CounterLine; nothing between shared turns).
// A player who is loading the mission, is on the way back or is awaited by a launch or drop wait is not named (the wait
// box says it), and one who left is not either.
// Break: LineText names this player among the watchers, or one who loads, has dropped or is awaited, or uses the singular for two, or names all the watchers.
class CoopTest_TurnCounterLines extends CoopScriptTest;

function Run()
{
	local int Slot;

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopDropWait'.static.Reset();    // a wait an earlier test left running would hide its guest
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerNames[2] = "Cy";
	class'CoopRoster'.default.PlayerNames[3] = "Di";
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	ExpectStr("the line with nobody else connected", class'CoopTurnCounter'.static.LineText(0, false), " ");
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	ExpectStr("the line with one watcher", class'CoopTurnCounter'.static.LineText(0, false), "Bob watches");
	class'CoopRoster'.default.PlayerStates[2] = class'CoopRoster'.const.PS_CONNECTED;
	ExpectStr("the line with two watchers", class'CoopTurnCounter'.static.LineText(0, false), "Bob, Cy watch");
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	ExpectStr("the line with a connected player a wait still awaits", class'CoopTurnCounter'.static.LineText(0, false), "Cy watches");
	class'CoopDropWait'.static.Reset();
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_LOADING;
	class'CoopRoster'.default.PlayerStates[2] = class'CoopRoster'.const.PS_RECONNECTING;
	ExpectStr("the line with a loading and a returning player", class'CoopTurnCounter'.static.LineText(0, false), " ");
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_LEFT;
	class'CoopRoster'.default.PlayerStates[2] = class'CoopRoster'.const.PS_CONNECTED;
	ExpectStr("the line with a watcher who left", class'CoopTurnCounter'.static.LineText(0, false), "Cy watches");
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.default.PlayerStates[3] = class'CoopRoster'.const.PS_CONNECTED;
	ExpectStr("the line with three watchers", class'CoopTurnCounter'.static.LineText(0, false), "3 players watch");
	ExpectStr("the line in another player's turn", class'CoopTurnCounter'.static.LineText(2, false), "You watch");
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
	ExpectStr("the line in a running shared turn", class'CoopTurnCounter'.static.LineText(0, true), "Players not ready");
	class'CoopSharedTurn'.default.bTurnActive = false;
	ExpectStr("the line between shared turns", class'CoopTurnCounter'.static.LineText(0, true), " ");
	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		class'CoopRoster'.default.PlayerStates[Slot] = class'CoopRoster'.const.PS_NONE;
	}
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
