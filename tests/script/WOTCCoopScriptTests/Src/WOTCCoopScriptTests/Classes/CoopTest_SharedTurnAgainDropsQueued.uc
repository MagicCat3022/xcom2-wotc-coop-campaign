// When the XCOM turn begins again while players wait for the token, the host empties its queue: every waiting guest
// hears "CoopTokenRefused" (its order then drops with a notice), and the host's own order drops with one notice.
// Break: CoopSharedTurn.OnInitiativeBegun empties the queue silently (the guest waits for a token that never comes), or
// drops the host's order with no notice.
class CoopTest_SharedTurnAgainDropsQueued extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local XComGameState Frame;
	local XComGameState_AIGroup XCom;
	local XComGameState_Unit Soldier;

	Net = TestNet();
	Net.bServerConnection = true;
	SharedTurnHost(Ints(1));
	Frame = NewFrame();
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	XCom = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, Soldier);
	Submit(Frame);
	class'CoopSharedTurn'.static.TakeRequest(1);
	KeepOrder(Soldier.ObjectID);

	class'CoopSharedTurn'.static.OnInitiativeBegun(XCom);
	ExpectInts("the refusal sent", Net.LastInts("CoopTokenRefused"), Ints(1));
	Expect(class'CoopSharedTurn'.default.Queue.Length == 0, "the queue still holds" @ class'CoopSharedTurn'.static.SlotList(class'CoopSharedTurn'.default.Queue));
	Expect(!class'CoopSharedTurn'.default.bPending, "the host's order is still kept");
	ExpectStr("the host's notices", Toasts(), "The turn was interrupted. Give the order again.");
	class'CoopRoster'.default.Toasts.Length = 0;
}
