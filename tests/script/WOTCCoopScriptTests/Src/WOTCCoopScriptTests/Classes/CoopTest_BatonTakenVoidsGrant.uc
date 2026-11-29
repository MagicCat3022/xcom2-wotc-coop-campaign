// A guest told that the host took the baton ("CoopBatonTaken", CoopSession.HostTookBaton) drops a grant still pending
// there, so a later load cannot complete it, and gives back a baton it took meanwhile with its unsent batch. Two
// players: the host takes the baton back while its grant still waits on the guest's frames.
// Break: HostTookBaton keeps the pending grant, or keeps a baton the guest holds.
class CoopTest_BatonTakenVoidsGrant extends CoopScriptTest;

function Run()
{
	local CoopSession Session;
	local array<byte> NoParams;

	Session = new class'CoopSession';
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bGrantPending = true;
	Session.OnRemoteCommand("CoopBatonTaken", NoParams);
	Expect(!class'CoopSession'.default.bGrantPending, "the pending grant survived the host taking the baton");

	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.BatchObjects = Ints(41);
	Session.OnRemoteCommand("CoopBatonTaken", NoParams);
	Expect(!class'CoopSession'.default.bHasBaton, "the guest kept the baton the host took");
	ExpectInt("objects in the guest's unsent batch", class'CoopSession'.default.BatchObjects.Length, 0);
}
