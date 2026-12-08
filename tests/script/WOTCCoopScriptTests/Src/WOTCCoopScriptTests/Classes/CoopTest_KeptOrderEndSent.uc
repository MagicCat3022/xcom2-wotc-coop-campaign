// An order this machine keeps shows here and goes to the others; when it ends, its marks go here and the others hear
// "-".
// Break: CoopKeptOrder.Keep sends nothing, or End leaves the marks or sends nothing.
class CoopTest_KeptOrderEndSent extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	Net.bClientConnection = true;
	SharedTurnGuest(1);
	KeepOrder(12);
	Expect(class'CoopKeptOrder'.static.Of(1).bOn, "the kept order does not show here");
	ExpectStr("the order sent", Net.LastSlotLine("CoopKeptOrder"), "1 12,0,0,0,0,0,0,0,0,0,0,-");

	class'CoopKeptOrder'.static.End("test");
	Expect(!class'CoopKeptOrder'.static.Of(1).bOn, "the ended order still shows here");
	ExpectStr("the end sent", Net.LastSlotLine("CoopKeptOrder"), "1 -");
}
