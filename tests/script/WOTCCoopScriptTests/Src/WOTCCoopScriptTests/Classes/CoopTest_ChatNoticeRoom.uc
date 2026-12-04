// A chat line that arrives while the window is hidden shows as a notice of the game's own: three on the Avenger (as the
// Avenger feed), two in a mission, where the notices stack up from the bottom right. A hidden line that waits is the
// sender's name and text, escaped. Reset drops them with the hidden state.
// Break: CoopChat.NoticeRoom has one cap for both layers, QueueNotice keeps raw markup, or Reset keeps the hidden state.
class CoopTest_ChatNoticeRoom extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.NoticeRoom(2, false), "the Avenger had no room for a third notice");
	Expect(!class'CoopChat'.static.NoticeRoom(3, false), "the Avenger took a fourth notice");
	Expect(class'CoopChat'.static.NoticeRoom(1, true), "a mission had no room for a second notice");
	Expect(!class'CoopChat'.static.NoticeRoom(2, true), "a mission took a third notice");

	class'CoopChat'.static.Reset();
	class'CoopChat'.static.QueueNotice(1, "<b>hi</b>");
	ExpectInt("a hidden line waits", class'CoopChat'.default.NoticeWaiting.Length, 1);
	Expect(InStr(class'CoopChat'.default.NoticeWaiting[0], "<b>") < 0, "the notice kept the line's markup");
	class'CoopChat'.default.bHidden = true;
	class'CoopChat'.static.Reset();
	ExpectInt("the waiting notices were dropped", class'CoopChat'.default.NoticeWaiting.Length, 0);
	Expect(!class'CoopChat'.default.bHidden, "the hidden state survived the session");
}
