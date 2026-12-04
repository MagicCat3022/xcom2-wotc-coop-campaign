// A chat line that arrives while the window is hidden shows as a notice of the game's own: three on the Avenger (as the
// Avenger feed), one over a game screen that owns the Avenger's bottom left (the Armory), two in a mission, where the
// notices stack up from the bottom right. A hidden line that waits is the sender's name (the banner's title) and the text
// under it, escaped and cut at a word boundary within NOTICE_CHARS characters. Reset drops them with the hidden state.
// Break: CoopChat.NoticeRoom has one cap for all three, QueueNotice keeps raw markup or a long text, or Reset keeps the hidden state.
class CoopTest_ChatNoticeRoom extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.NoticeRoom(2, false), "the Avenger had no room for a third notice");
	Expect(!class'CoopChat'.static.NoticeRoom(3, false), "the Avenger took a fourth notice");
	Expect(class'CoopChat'.static.NoticeRoom(1, true), "a mission had no room for a second notice");
	Expect(!class'CoopChat'.static.NoticeRoom(2, true), "a mission took a third notice");
	Expect(class'CoopChat'.static.NoticeRoom(0, false, true), "an Armory had no room for a first notice");
	Expect(!class'CoopChat'.static.NoticeRoom(1, false, true), "an Armory took a second notice");
	Expect(class'CoopChat'.static.NoticeRoom(1, true, true), "a mission took the Armory's cap");

	class'CoopChat'.static.Reset();
	class'CoopChat'.static.QueueNotice(1, "<b>hi</b>");
	ExpectInt("a hidden line waits", class'CoopChat'.default.NoticeWaiting.Length, 1);
	Expect(InStr(class'CoopChat'.default.NoticeWaiting[0].Text, "<b>") < 0, "the notice kept the line's markup");
	class'CoopChat'.static.Reset();
	class'CoopChat'.static.QueueNotice(1, "Heading to the Armory too, then the Command room");
	Expect(Right(class'CoopChat'.default.NoticeWaiting[0].Text, 3) == "...", "a long line was not cut");
	ExpectStr("a long line is cut at the last space", class'CoopChat'.default.NoticeWaiting[0].Text, "Heading to the Armory too...");
	Expect(class'CoopChat'.default.NoticeWaiting[0].Title != "", "the notice has no sender as its title");
	Expect(class'CoopChat'.static.CutText("Squad is ready", class'CoopChat'.const.NOTICE_CHARS) == "Squad is ready", "a short line was cut");
	ExpectInt("a line of NOTICE_CHARS stays whole", Len(class'CoopChat'.static.CutText("123456789012345678901234567890", class'CoopChat'.const.NOTICE_CHARS)), 30);
	class'CoopChat'.default.bHidden = true;
	class'CoopChat'.static.Reset();
	ExpectInt("the waiting notices were dropped", class'CoopChat'.default.NoticeWaiting.Length, 0);
	Expect(!class'CoopChat'.default.bHidden, "the hidden state survived the session");
}
