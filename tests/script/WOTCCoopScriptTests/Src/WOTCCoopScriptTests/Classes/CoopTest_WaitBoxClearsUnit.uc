// In a mission the wait box keeps clear of the selected unit: it covers the unit's flag or body when it overlaps it or
// stands within GAP of it (CoopWaitPanel.Covers), and it then docks at the left edge under the objectives. The guide's
// "handing" shot (run 20261207-063447-test_guide_campaign) had the box at the right edge (x 1652, y 286, 256 x 100) on
// the selected soldier's flag (x 1591, y 309, 210 x 45). A unit in the middle of the view (the gallery's states) and a
// flag more than GAP away leave the box at the right edge, and the left spot is clear of a unit under the right one.
// Break: CoopWaitPanel.Covers misses an overlap, or leaves out GAP.
class CoopTest_WaitBoxClearsUnit extends CoopScriptTest;

function Run()
{
	local int Gap;

	Gap = class'CoopWaitPanel'.const.GAP;
	Expect(class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1591, 309, 210, 45), "the box at the right edge left the flag of the guide's handing shot uncovered");
	Expect(class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1700, 360, 80, 140), "the box left a body under it uncovered");
	Expect(class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1654 - 210 - Gap + 1, 309, 210, 45), "the box left a flag within GAP of its left side uncovered");
	Expect(class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1700, 383 + Gap - 1, 80, 140), "the box left a body within GAP of its bottom uncovered");
	Expect(!class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1654 - 210 - Gap, 309, 210, 45), "the box covered a flag GAP away");
	Expect(!class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 1000, 388, 210, 45), "the box covered a flag in the middle of the view");
	Expect(!class'CoopWaitPanel'.static.Covers(1654, 283, 256, 100, 920, 378, 80, 137), "the box covered a body in the middle of the view");
	Expect(!class'CoopWaitPanel'.static.Covers(class'CoopWaitPanel'.const.OBJECTIVES_MARGIN, 155, class'CoopWaitPanel'.const.MAX_WIDTH, 164, 1591, 309, 210, 45),
		"the widest box at the left edge covered a flag under the right edge's spot");
}
