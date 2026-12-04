// The words under "SHARED TURN" on a guest's turn counter (CoopSharedTurn.CounterLine): while nobody holds the token, that
// the last action goes to the players ("syncing") or that they watch it ("watching"), and, once the host waits for
// nothing, "to finish" (the dial counts the players still to finish). The holder reads "You act", another player's
// turn "Ann acts"; a player with an action in line hears whether it goes next or later. Each line is short enough for the
// counter's sub-label (22 characters) and says neither "token" nor "Shared turn" (the label says it).
// Break: CounterLine says "to finish" whenever nobody holds the token, tells a waiting player only who acts, or runs over
// the sub-label's width.
class CoopTest_SharedStatusDuringShow extends CoopScriptTest;

function Run()
{
	local array<int> Nobody, Line;
	local array<byte> Params;

	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerNames[2] = "Cy";
	SharedTurnGuest(1);
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SYNC);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line in the sync", class'CoopSharedTurn'.static.CounterLine(1), "syncing");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line in the show wait", class'CoopSharedTurn'.static.CounterLine(1), "watching");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_START);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line at the turn's start", class'CoopSharedTurn'.static.CounterLine(1), "syncing");
	Params = TokenStateParams(-1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line with the token free", class'CoopSharedTurn'.static.CounterLine(1), "to finish");
	class'CoopSharedTurn'.default.ReadySlots.AddItem(1);
	ExpectStr("the line of a player who pressed End Turn", class'CoopSharedTurn'.static.CounterLine(1), "to finish");
	class'CoopSharedTurn'.default.ReadySlots.Length = 0;

	Params = TokenStateParams(1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of the holder", class'CoopSharedTurn'.static.CounterLine(1), "You act");

	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line while the host acts", class'CoopSharedTurn'.static.CounterLine(1), "Ann acts");
	class'CoopSharedTurn'.default.bPending = true;
	ExpectStr("the line of a player with a kept action", class'CoopSharedTurn'.static.CounterLine(1), "Ann acts, you're next");
	class'CoopSharedTurn'.default.bPending = false;
	Line.AddItem(2);
	Line.AddItem(1);
	Params = TokenStateParams(0, Line);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of the second player in line", class'CoopSharedTurn'.static.CounterLine(1), "Ann acts, you're later");
	ExpectStr("the line of the first player in line", class'CoopSharedTurn'.static.CounterLine(2), "Ann acts, you're next");
	Expect(Len(class'CoopSharedTurn'.static.CounterLine(1)) <= 24, "the line of the second player in line is too long for the sub-label");
	Expect(InStr(class'CoopSharedTurn'.static.CounterLine(1), "oken") == INDEX_NONE, "the line says token");
	Expect(InStr(class'CoopSharedTurn'.static.CounterLine(1), "Shared turn") == INDEX_NONE, "the line repeats the label");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopSharedTurn'.static.Reset();
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
