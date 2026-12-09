// A campaign that became a co-op one inside its first mission: a later XCom turn whose begin splits its squad (every
// soldier unowned) waits for a guest that joined the running mission and still loads it, so the split counts the guest
// (Q167). A turn of a squad with an owned soldier splits nothing and waits for nobody.
// Break: CoopTacticalRuleset.StartHoldKind holds no turn after the first (the guest that loads gets its soldiers a turn
// later: run 20261209-130037-test_firstmission_restart-dssjohtd), holds every turn, or CoopDropWait.OnItsWay lets a guest
// that joined the running mission go while it loads.
class CoopTest_SplitTurnHoldsForJoiningGuest extends CoopScriptTest;

function Run()
{
	local array<int> Owners;
	local CoopRoster Roster;
	local bool bSplitAtStart;

	bSplitAtStart = class'CoopTactical'.default.bSplitXComGroupAtStart;
	class'CoopTactical'.default.bSplitXComGroupAtStart = true;
	Owners = Ints(-1, -1, -1, -1);
	ExpectInt("what a per-player turn of an unowned squad waits for", class'CoopTacticalRuleset'.static.StartHoldKind(false, false, false, Owners),
		class'CoopTacticalRuleset'.const.HOLD_SQUAD_SPLIT);
	Owners[2] = 1;
	ExpectInt("what a turn of a squad with an owned soldier waits for", class'CoopTacticalRuleset'.static.StartHoldKind(false, false, false, Owners),
		class'CoopTacticalRuleset'.const.HOLD_NONE);
	class'CoopTactical'.default.bSplitXComGroupAtStart = bSplitAtStart;

	HostInMission();
	class'CoopRole'.static.SlotConnected(1, 0);
	class'CoopDropWait'.static.JoinAccepted(1);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Expect(class'CoopDropWait'.static.OnItsWay(1) != "", "the guest that joined the running mission and loads it does not hold the turn");
}
