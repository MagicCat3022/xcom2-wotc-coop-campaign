// A player whose order waits keeps hearing where it stands while nobody holds the token, in the sync and the show after
// each action (CoopSharedTurn.CounterLine): "You're next" when its order goes next, "Your order waits" behind another
// player's. The counter said "syncing" and "watching" there, and the order's place went from the screen for about a
// second at every action.
// Break: CounterLine gives no line, or a line of the sync or the show, to a player with an order in line while nobody
// holds the token.
class CoopTest_SharedNextThroughSync extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerNames[2] = "Cy";
	SharedTurnGuest(1);
	class'CoopSharedTurn'.default.bPending = true;
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SYNC);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of a kept order while the last action goes to the players", class'CoopSharedTurn'.static.CounterLine(1),
		"You're next");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of a kept order while the players watch the last action", class'CoopSharedTurn'.static.CounterLine(1),
		"You're next");
	class'CoopSharedTurn'.default.bPending = false;
	Params = TokenStateParams(-1, Ints(2, 1), class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of the second player in line while the players watch the last action",
		class'CoopSharedTurn'.static.CounterLine(1), "Your order waits");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopSharedTurn'.static.Reset();
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
