// The words under "SHARED TURN" on a guest's turn counter (CoopSharedTurn.CounterLine): while nobody holds the token and
// the turn's first frames or the last action go to the players or the players watch it, none (the counter keeps its
// last line); once the host waits for nothing, "Players not ready" (the dial counts the players still to finish). The
// holder reads "You are acting", another player's turn "Ann is acting"; a player with an order in line hears whether it
// goes next or waits (CoopTest_SharedNextThroughSync: also while nobody holds the token). Each line is short enough for
// the counter's sub-label (22 characters) and says neither "token" nor "Shared turn" (the label says it).
// Break: CounterLine names the sync or the show ("syncing", "watching"), says "Players not ready" whenever nobody holds
// the token, tells a waiting player only who acts, or runs over the sub-label's width.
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
	ExpectStr("the line in the sync", class'CoopSharedTurn'.static.CounterLine(1), "");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line in the show wait", class'CoopSharedTurn'.static.CounterLine(1), "");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_START);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line at the turn's start", class'CoopSharedTurn'.static.CounterLine(1), "");
	Params = TokenStateParams(-1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line with the token free", class'CoopSharedTurn'.static.CounterLine(1), "Players not ready");
	class'CoopSharedTurn'.default.ReadySlots.AddItem(1);
	ExpectStr("the line of a player who pressed End Turn", class'CoopSharedTurn'.static.CounterLine(1), "Players not ready");
	class'CoopSharedTurn'.default.ReadySlots.Length = 0;

	Params = TokenStateParams(1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of the holder", class'CoopSharedTurn'.static.CounterLine(1), "You are acting");

	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line while the host acts", class'CoopSharedTurn'.static.CounterLine(1), "Ann is acting");
	class'CoopSharedTurn'.default.bPending = true;
	ExpectStr("the line of a player with a kept order", class'CoopSharedTurn'.static.CounterLine(1), "You're next after Ann");
	class'CoopSharedTurn'.default.bPending = false;
	Line.AddItem(2);
	Line.AddItem(1);
	Params = TokenStateParams(0, Line);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the line of the second player in line", class'CoopSharedTurn'.static.CounterLine(1), "Your order waits");
	ExpectStr("the line of the first player in line", class'CoopSharedTurn'.static.CounterLine(2), "You're next after Ann");
	Expect(Len(class'CoopSharedTurn'.static.CounterLine(2)) <= 22, "the line of the first player in line is too long for the sub-label");
	Expect(InStr(class'CoopSharedTurn'.static.CounterLine(1), "oken") == INDEX_NONE, "the line says token");
	Expect(InStr(class'CoopSharedTurn'.static.CounterLine(1), "Shared turn") == INDEX_NONE, "the line repeats the label");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopSharedTurn'.static.Reset();
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
