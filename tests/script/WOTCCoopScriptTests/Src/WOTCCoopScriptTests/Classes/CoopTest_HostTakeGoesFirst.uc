// While the host's take waits for the holder's edit screen, a guest's forced request (its own soldier's Armory) gets
// "CoopBatonBusy" (to that guest, naming the host); the host still gets control.
// Break: the guest's forced request replaces the host's take, and the host loses its Take control button.
class CoopTest_HostTakeGoesFirst extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(1);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantRequested = true;
	class'CoopSession'.default.RequestFromSlot = 0;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 1, 1)));
	ExpectInts("the answer to player 2 (receiver, player promised control)", Net.LastInts("CoopBatonBusy"), Ints(2, 0));
	ExpectInt("grants", Net.Count("CoopBatonGrant"), 0);
	ExpectInt("the player promised control", class'CoopSession'.default.RequestFromSlot, 0);
}
