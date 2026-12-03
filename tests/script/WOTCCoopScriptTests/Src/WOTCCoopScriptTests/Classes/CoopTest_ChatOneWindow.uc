// A machine has one chat window: it gets a new one only where it has none, whatever the window's class (a guest in a
// mission has the game's own; a second window crashes the screen), and the game's window gets the co-op keys while
// ours has them.
// Break: CoopChat.NeedsWindow answers true while one window exists, or NeedsKeys answers false for the game's window.
class CoopTest_ChatOneWindow extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.NeedsWindow(0), "no window: a new one");
	Expect(!class'CoopChat'.static.NeedsWindow(1), "a window exists: no second one");
	Expect(!class'CoopChat'.static.NeedsWindow(2), "two windows: no third one");
	Expect(class'CoopChat'.static.NeedsKeys(false), "the game's window sends the Steam name until it gets the co-op keys");
	Expect(!class'CoopChat'.static.NeedsKeys(true), "our window sends the co-op name itself");
}
