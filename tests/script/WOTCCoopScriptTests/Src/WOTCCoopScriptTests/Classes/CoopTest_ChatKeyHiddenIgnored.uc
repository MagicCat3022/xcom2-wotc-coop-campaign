// The chat key does nothing while a game screen hides the window: it is not taken, so it goes on to the screen, and
// no open request waits for a window that stays hidden.
// Break: CoopChat.KeyOpen or Open takes the key, or queues an open request, while the window is hidden.
class CoopTest_ChatKeyHiddenIgnored extends CoopScriptTest;

function Run()
{
	class'CoopChat'.static.Reset();
	class'CoopChat'.default.bHidden = true;
	Expect(!class'CoopChat'.static.KeyOpen(), "the key was taken while the window was hidden");
	class'CoopChat'.static.Open();
	Expect(!class'CoopChat'.default.bOpenWhenReady, "an open request waited for a hidden window");
	class'CoopChat'.static.Reset();
}
