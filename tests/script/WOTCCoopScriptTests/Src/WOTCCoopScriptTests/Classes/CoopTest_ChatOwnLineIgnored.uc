// With three or four players the host forwards a guest's line to every guest, its sender too: the sender shows its own
// line when it sends it, so the line that comes back is dropped (a second copy would stay in the chat window).
// Break: CoopChat.IsOwnLine answers false.
class CoopTest_ChatOwnLineIgnored extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.IsOwnLine(1, 1), "Bob's line that the host forwarded back to Bob");
	Expect(!class'CoopChat'.static.IsOwnLine(1, 2), "Bob's line on Cat's machine");
	Expect(!class'CoopChat'.static.IsOwnLine(0, 1), "the host's line on Bob's machine");
}
