// The host presses Take control back while the lent player is no longer connected: the lend ends at once. No recall goes
// out, and no dialog opens again for a guest that cannot close its screen.
// Break: OnTakeBack sends the recall and keeps the lend open without checking that the guest is connected.
class CoopTest_TakeBackWithGuestGone extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSquadLend Lend;

	Net = TestNet();
	BatonPlayers(0);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSquadLend'.default.bLent = true;
	class'CoopSquadLend'.default.LendTo = 1;

	Lend = new class'CoopSquadLend';
	Lend.OnTakeBack();
	Expect(!class'CoopSquadLend'.default.bLent, "the lend of the guest that left is still open");
	ExpectInt("\"CoopBatonRecall\" sent", Net.Count("CoopBatonRecall"), 0);
	class'CoopSquadLend'.default.bLent = false;
}
