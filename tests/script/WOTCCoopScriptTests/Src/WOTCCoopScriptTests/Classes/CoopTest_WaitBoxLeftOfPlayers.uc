// The off-mission wait box is centred at UI x 960 and the CO-OP PLAYERS panel starts at 1252, so the box is at most
// 560 wide there and a long line wraps: the host's "Waiting for ... to rejoin the Avenger" line is 78 characters, and 94
// with a long Steam name. In a mission (a box under the turn banner) the width follows the text as before.
// Break: CoopWaitPanel.WidthFor leaves out the off-mission cap, caps a mission's box too, or LinesFor counts the text
// as one line.
class CoopTest_WaitBoxLeftOfPlayers extends CoopScriptTest;

function Run()
{
	local int Y, Width;

	Y = class'CoopWaitPanel'.const.STATUS_Y;
	Width = class'CoopWaitPanel'.static.WidthFor(78, Y);
	Expect(960 + Width / 2 <= 1252 - 12, "off a mission a 78-character line gives a box" @ Width @ "wide, over the player panel");
	Width = class'CoopWaitPanel'.static.WidthFor(94, Y);
	Expect(960 + Width / 2 <= 1252 - 12, "off a mission a 94-character line gives a box" @ Width @ "wide, over the player panel");
	ExpectInt("the lines of the 94-character line off a mission", class'CoopWaitPanel'.static.LinesFor(94, Width), 2);
	ExpectInt("a short line off a mission", class'CoopWaitPanel'.static.WidthFor(10, Y), class'CoopWaitPanel'.const.MIN_WIDTH);
	ExpectInt("the 94-character line under the turn banner", class'CoopWaitPanel'.static.WidthFor(94, 220), 94 * class'CoopWaitPanel'.const.CHAR_PX + class'CoopWaitPanel'.const.TEXT_PAD);
	ExpectInt("one line fits in a mission's box", class'CoopWaitPanel'.static.LinesFor(94, 800), 1);
}
