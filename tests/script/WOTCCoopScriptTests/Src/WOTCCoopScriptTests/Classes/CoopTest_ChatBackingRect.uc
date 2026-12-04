// The chat window's dark backing is as tall as the lines that show: it grows by a row per line, a long line takes
// two rows, it is as wide as the longest line, and with the input row open it spans the row and the toggles above
// it. Nothing is backed while no line shows and the row is closed. A line shows for LINE_SECONDS.
// Break: CoopChat.BackingRect, RowsOf or LiveRows count a line as one row, ignore the open row, or keep an old line.
class CoopTest_ChatBackingRect extends CoopScriptTest;

function Run()
{
	local array<CoopChat.ShownLine> Lines;
	local CoopChat.ShownLine Line;
	local int X, Y, W, H, Rows, Chars, ShortH, TwoH;

	Expect(!class'CoopChat'.static.BackingRect(0, 0, false, X, Y, W, H), "an empty window was backed");
	Expect(class'CoopChat'.static.BackingRect(1, 20, false, X, Y, W, H), "a line was not backed");
	ShortH = H;
	Expect(Y + H == class'CoopChat'.const.LINES_BOTTOM + class'CoopChat'.const.BACK_PAD, "the backing did not end under the last line");
	Expect(class'CoopChat'.static.BackingRect(2, 20, false, X, Y, W, H), "two lines were not backed");
	TwoH = H;
	ExpectInt("a row more is one line more", TwoH - ShortH, class'CoopChat'.const.LINE_H);
	Expect(class'CoopChat'.static.BackingRect(1, 60, false, X, Y, W, H), "a long line was not backed");
	Expect(W > 100, "a longer line did not widen the backing");
	Expect(class'CoopChat'.static.BackingRect(0, 0, true, X, Y, W, H), "the open row was not backed");
	ExpectInt("the open row's backing is the window wide", W, class'CoopChat'.const.BACK_W);
	Expect(Y <= class'CoopChat'.const.ROW_TOP && Y + H >= class'CoopChat'.const.ROW_BOTTOM, "the open row's backing missed the toggles or the field");
	Expect(class'CoopChat'.static.BackingRect(40, 200, false, X, Y, W, H), "many lines were not backed");
	ExpectInt("many lines are capped", H, class'CoopChat'.const.MAX_ROWS * class'CoopChat'.const.LINE_H + 2 * class'CoopChat'.const.BACK_PAD);

	ExpectInt("a short line is one row", class'CoopChat'.static.RowsOf(20), 1);
	ExpectInt("a line past the wrap is two rows", class'CoopChat'.static.RowsOf(class'CoopChat'.const.ROW_CHARS + 1), 2);
	ExpectInt("the font tag does not count", class'CoopChat'.static.CharsOf("<font color='#FDCE2B'>Bob: hi</font>"), 7);

	Line.At = 100;
	Line.Rows = 2;
	Line.Chars = 90;
	Lines.AddItem(Line);
	Line.At = 105;
	Line.Rows = 1;
	Line.Chars = 30;
	Lines.AddItem(Line);
	Rows = class'CoopChat'.static.LiveRows(Lines, 106, Chars);
	ExpectInt("both lines show", Rows, 3);
	ExpectInt("the longest line sets the width", Chars, 90);
	Rows = class'CoopChat'.static.LiveRows(Lines, 100 + class'CoopChat'.const.LINE_SECONDS + 1, Chars);
	ExpectInt("the old line is gone", Rows, 1);
	Rows = class'CoopChat'.static.LiveRows(Lines, 200, Chars);
	ExpectInt("no line shows long after", Rows, 0);
}
