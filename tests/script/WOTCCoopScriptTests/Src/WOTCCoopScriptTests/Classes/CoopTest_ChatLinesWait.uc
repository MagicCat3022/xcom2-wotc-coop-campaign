// Lines that come while no chat window has loaded wait for it, oldest first, and no more than MAX_WAITING of them (the
// newest): a guest that loads a mission for a minute while the others chat keeps the latest lines.
// Break: CoopChat.Queued keeps every line, or drops the newest instead of the oldest.
class CoopTest_ChatLinesWait extends CoopScriptTest;

function Run()
{
	local array<string> Lines;
	local int i;

	Lines = class'CoopChat'.static.Queued(Lines, "one");
	Lines = class'CoopChat'.static.Queued(Lines, "two");
	ExpectInt("two lines wait", Lines.Length, 2);
	ExpectStr("the oldest first", Lines[0], "one");
	Lines.Length = 0;
	for (i = 1; i <= class'CoopChat'.const.MAX_WAITING + 2; i++)
	{
		Lines = class'CoopChat'.static.Queued(Lines, "line " $ i);
	}
	ExpectInt("the newest lines wait", Lines.Length, class'CoopChat'.const.MAX_WAITING);
	ExpectStr("the first that still waits", Lines[0], "line 3");
	ExpectStr("the last", Lines[Lines.Length - 1], "line " $ (class'CoopChat'.const.MAX_WAITING + 2));
}
