// With 3-4 players a guest's connection closes: the host waits for the roll call, and takes control back only when the
// guest that left held it. While another guest holds control the host stays out.
// Break: the host takes control back when a guest without control leaves: it and the guest with control both hold it,
// and that guest's batches come back to it.
class CoopTest_HolderStaysWhenGuestLeaves extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	class'CoopSession'.default.bMirrorClient = false;
	BatonPlayers(0, Ints(1, 2, 3));
	class'CoopSession'.default.HolderSlot = 2;

	Session.OnConnectionClosed(-1);
	class'CoopRole'.default.RollReplies = Ints(2, 3);
	class'CoopRole'.static.RollCallDone();
	Expect(!class'CoopSession'.default.bHasBaton, "the host took control when player 1 left while player 2 holds it");

	BatonPlayers(0, Ints(1, 2, 3));
	class'CoopSession'.default.HolderSlot = 2;
	Session.OnConnectionClosed(-1);
	class'CoopRole'.default.RollReplies = Ints(1, 3);
	class'CoopRole'.static.RollCallDone();
	Expect(class'CoopSession'.default.bHasBaton, "the host did not take control back when player 2, who held it, left");
}
