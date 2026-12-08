// In a running shared turn the turn counter keeps its last line through the sync and the show after an action, which
// pass in about a second, and names whom the turn waits for only once they last 2 s (CoopTurnCounter.SharedLine): the
// host names the guest whose acknowledgement or "CoopShown" is missing. At the turn's start, with no line yet, it says
// that players are not ready. The counter flickered "syncing" and "watching" at every action.
// Break: SharedLine shows a passing state's own line at once, shows the wait before 2 s, or never shows it.
class CoopTest_TurnCounterHeldLine extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopTurnCounter'.static.ForgetShared();
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_START;
	class'CoopSharedTurn'.default.SyncAckSlots = Ints(1);
	ExpectStr("the line at the turn's start", class'CoopTurnCounter'.static.SharedLine(0, 100.0), "Players not ready");
	class'CoopSharedTurn'.default.Holder = 0;
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_HELD;
	ExpectStr("the line while Ann acts", class'CoopTurnCounter'.static.SharedLine(0, 101.0), "You are acting");
	class'CoopSharedTurn'.default.Holder = class'CoopSharedTurn'.const.NOBODY;
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_SYNC;
	ExpectStr("the line as the action goes to Bob", class'CoopTurnCounter'.static.SharedLine(0, 102.0), "You are acting");
	ExpectStr("the line 1.5 s into the sync", class'CoopTurnCounter'.static.SharedLine(0, 103.5), "You are acting");
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_SHOWN;
	class'CoopSharedTurn'.default.ShownMissing = Ints(1);
	ExpectStr("the line 2 s after the action ended, while Bob watches it", class'CoopTurnCounter'.static.SharedLine(0, 104.0),
		"Waiting for Bob");
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_FREE;
	ExpectStr("the line once the host waits for nobody", class'CoopTurnCounter'.static.SharedLine(0, 104.5), "Players not ready");
	class'CoopTurnCounter'.static.ForgetShared();
	class'CoopSharedTurn'.static.Reset();
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
