// A session that ends drops the lines and the open request that waited for a chat window: the next session's window
// neither shows a line of another host nor opens its input row by itself.
// Break: CoopChat.Reset leaves the lines, or the open request, in place.
class CoopTest_ChatResetOnSessionEnd extends CoopScriptTest;

function Run()
{
	class'CoopChat'.default.Waiting = class'CoopChat'.static.Queued(class'CoopChat'.default.Waiting, "an old line");
	class'CoopChat'.default.bOpenWhenReady = true;
	class'CoopChat'.static.Reset();
	ExpectInt("lines waiting after the session ended", class'CoopChat'.default.Waiting.Length, 0);
	Expect(!class'CoopChat'.default.bOpenWhenReady, "an open request survived the session");
}
