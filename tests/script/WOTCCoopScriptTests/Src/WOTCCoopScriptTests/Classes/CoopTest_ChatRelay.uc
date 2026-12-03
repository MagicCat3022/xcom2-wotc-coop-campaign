// With three or four players the host forwards a guest's line to the other guests; with one guest, or on a guest, a
// line is not forwarded (the sender already shows it, and a guest talks to the host only).
// Break: CoopChat.RelayWanted answers true for one guest, or for a guest.
class CoopTest_ChatRelay extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.RelayWanted(false, 2), "the host with two guests forwards");
	Expect(class'CoopChat'.static.RelayWanted(false, 3), "the host with three guests forwards");
	Expect(!class'CoopChat'.static.RelayWanted(false, 1), "the host with one guest sends it back to its sender");
	Expect(!class'CoopChat'.static.RelayWanted(false, 0), "the host with no guest forwards nothing");
	Expect(!class'CoopChat'.static.RelayWanted(true, 3), "a guest forwards nothing");
}
