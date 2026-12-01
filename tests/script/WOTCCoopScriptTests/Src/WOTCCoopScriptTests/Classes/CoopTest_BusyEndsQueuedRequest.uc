// A request the holder had promised to grant after its edit screen ("CoopBatonDeferred") ends when the holder answers
// "CoopBatonBusy" (another player's request goes first): the player may ask again.
// Break: "CoopBatonBusy" leaves the request queued: the Ask button stays hidden and the Control box says the holder
// hands over after closing their screen.
class CoopTest_BusyEndsQueuedRequest extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(2);
	class'CoopSession'.default.bRequestSent = true;
	class'CoopSession'.default.bRequestQueued = true;

	Session.OnRemoteCommand("CoopBatonBusy", IntParams(Ints(2, 0)));
	Expect(class'CoopBatonPanel'.static.CanAsk(), "the Ask button stays hidden");
}
