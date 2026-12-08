// With two guests, the host passes a guest's order on, as it came, so the other guest sees it too.
// Break: CoopKeptOrder.Receive keeps a guest's order on the host only.
class CoopTest_KeptOrderPassedOn extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	Net.bServerConnection = true;
	SharedTurnHost(Ints(1, 2));
	class'CoopKeptOrder'.static.Receive(1, "12,3,4,1,15,7,8,2,0,0,0,-");
	ExpectStr("the order passed on", Net.LastSlotLine("CoopKeptOrder"), "1 12,3,4,1,15,7,8,2,0,0,0,-");
	class'CoopKeptOrder'.static.ForgetAll("test over");
}
