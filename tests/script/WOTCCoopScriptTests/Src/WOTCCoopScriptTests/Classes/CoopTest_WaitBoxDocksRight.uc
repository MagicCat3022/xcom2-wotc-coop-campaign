// The wait box docks at the right edge (under the turn counter in a mission, under the co-op widget off a mission), so
// it is at most MAX_WIDTH wide and a long line wraps: the host's "Waiting for ... to rejoin the Avenger" line is 78
// characters, and 94 with a long Steam name. In a mission the box keeps inside the right-edge strip (UI x 1440 and
// right), and a short line gives a short box.
// Break: CoopWaitPanel.WidthFor leaves out the cap, or LinesFor counts the text as one line.
class CoopTest_WaitBoxDocksRight extends CoopScriptTest;

function Run()
{
	local int Width;

	Width = class'CoopWaitPanel'.static.WidthFor(78);
	ExpectInt("the width of a 78-character line", Width, class'CoopWaitPanel'.const.MAX_WIDTH);
	ExpectInt("the lines of the 78-character line", class'CoopWaitPanel'.static.LinesFor(78, Width), 2);
	ExpectInt("the lines of the 94-character line", class'CoopWaitPanel'.static.LinesFor(94, Width), 2);
	Expect(1920 - class'CoopWaitPanel'.const.MISSION_MARGIN - Width >= 1440, "in a mission a long line gives a box" @ Width @ "wide, left of the right-edge strip");
	ExpectInt("a short line", class'CoopWaitPanel'.static.WidthFor(10), 10 * class'CoopWaitPanel'.const.CHAR_PX + class'CoopWaitPanel'.const.TEXT_PAD);
	ExpectInt("one line of a short text", class'CoopWaitPanel'.static.LinesFor(10, class'CoopWaitPanel'.static.WidthFor(10)), 1);
}
