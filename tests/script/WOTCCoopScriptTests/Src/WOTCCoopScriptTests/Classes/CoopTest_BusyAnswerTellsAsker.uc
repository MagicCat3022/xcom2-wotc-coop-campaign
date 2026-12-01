// A player whose request the holder cannot answer yet ("CoopBatonBusy") may ask again, and its toast names the holder
// and the player whose request comes first.
// Break: CoopSession ignores "CoopBatonBusy": the request stays sent and the Ask button stays "Asked..." until it times
// out.
class CoopTest_BusyAnswerTellsAsker extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(2);
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopActivity'.default.SlotControl = Ints(1, 0, 0);
	class'CoopActivity'.default.SlotText.Length = 0;
	class'CoopActivity'.default.SlotText.AddItem("On the Avenger");
	class'CoopActivity'.default.SlotAt = Ints(class'CoopMissionLoading'.static.ClockSeconds());
	class'CoopSession'.default.bRequestSent = true;

	Session.OnRemoteCommand("CoopBatonBusy", IntParams(Ints(2, 1)));
	Expect(!class'CoopSession'.default.bRequestSent, "the request still counts as sent");
	ExpectStr("toasts", Toasts(), "Ann is answering Bob's request. Ask again in a moment.");
}
