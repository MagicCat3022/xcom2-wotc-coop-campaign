// When a guest's connection closes, its order no longer shows on the host, and the other guests hear that it ended.
// Break: CoopSharedTurn.OnGuestGone leaves the order of the guest who left on the map.
class CoopTest_KeptOrderOfGoneGuest extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	Net.bServerConnection = true;
	SharedTurnHost(Ints(1, 2));
	class'CoopKeptOrder'.static.Receive(1, "12,3,4,1,15,7,8,2,0,0,0,-");
	class'CoopSharedTurn'.static.OnGuestGone(none, 1);
	Expect(!class'CoopKeptOrder'.static.Of(1).bOn, "the order of the guest who left still shows");
	ExpectStr("the end sent", Net.LastSlotLine("CoopKeptOrder"), "1 -");
}
