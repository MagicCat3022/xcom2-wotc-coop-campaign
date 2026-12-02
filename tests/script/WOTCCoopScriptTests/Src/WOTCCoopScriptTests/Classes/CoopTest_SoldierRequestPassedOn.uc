// With 3-4 players the host passes a guest's soldier request on to the guest with control with its soldier and work,
// so that guest's holder decides as for a soldier request (CoopSession.REQUEST_SOLDIER).
// Break: the passed-on request drops the soldier and the work: the holder's prompt cannot say what the guest changes.
class CoopTest_SoldierRequestPassedOn extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 1;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, class'CoopSession'.const.REQUEST_SOLDIER, -1, 55,
		class'CoopActivity'.const.WORK_LOADOUT)));
	ExpectInts("the request passed on (asker, kind, holder, soldier, work)", Net.LastInts("CoopBatonRequest"),
		Ints(2, class'CoopSession'.const.REQUEST_SOLDIER, 1, 55, class'CoopActivity'.const.WORK_LOADOUT));
}
