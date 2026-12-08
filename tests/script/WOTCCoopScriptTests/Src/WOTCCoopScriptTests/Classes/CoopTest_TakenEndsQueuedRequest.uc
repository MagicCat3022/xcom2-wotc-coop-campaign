// A guest's request that the holder promised to grant after its edit screen ("CoopBatonDeferred") ends when the host
// takes control ("CoopBatonTaken": that holder left, CoopSession.GuestsGone): the guest may ask again, and a toast says
// the host took control.
// Break: HostTookBaton leaves the request: the Ask button stays hidden and the Control box says the holder hands over
// after closing their screen, until the guest reconnects.
class CoopTest_TakenEndsQueuedRequest extends CoopScriptTest;

function Run()
{
	local CoopSession Session;
	local array<byte> NoParams;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(2);
	class'CoopSession'.default.bRequestSent = true;
	class'CoopSession'.default.bRequestQueued = true;

	Session.OnRemoteCommand("CoopBatonTaken", NoParams);
	Expect(class'CoopBatonPanel'.static.CanAsk(), "the Ask button stays hidden");
	ExpectText("toasts", Toasts(), "took command");
}
