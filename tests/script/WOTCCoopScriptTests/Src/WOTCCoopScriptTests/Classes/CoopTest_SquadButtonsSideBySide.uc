// Squad Select's Slot and Player buttons stand side by side, whatever width the game gives the Slot button: the lab's
// layout check (run 20261204-055240-test_guide_campaign) found "Slot 1" at x 20, 150 wide, under the Player button at
// x 140. A fixed 120 apart overlaps once the Slot button is wider than 120.
// Break: UIScreenListener_CoopSquadAssign.OwnerX places the Player button at a fixed offset from the Slot button.
class CoopTest_SquadButtonsSideBySide extends CoopScriptTest;

function Run()
{
	local int Width, OwnerX;

	for (Width = 60; Width <= 300; Width += 30)
	{
		OwnerX = class'UIScreenListener_CoopSquadAssign'.static.OwnerX(20, Width);
		Expect(OwnerX > 20 + Width, "a Slot button 20 + " $ Width $ " wide ends before the Player button at " $ OwnerX);
	}
}
