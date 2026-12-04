// The docked co-op bar is never narrower than the player panel under it, so the panel hangs flush from the bar's right
// part; a bar with more buttons than that is as wide as they need.
// Break: CoopBatonPanel.BarWidth returns the content width, or MinWidth differs from the player panel's width.
class CoopTest_DockedBarWidth extends CoopScriptTest;

function Run()
{
	ExpectInt("the bar's least width", class'CoopBatonPanel'.const.MinWidth, class'CoopPlayersPanel'.const.PANEL_W);
	ExpectInt("a bar of 340 px of content", int(class'CoopBatonPanel'.static.BarWidth(340.0)), class'CoopPlayersPanel'.const.PANEL_W);
	ExpectInt("a bar of 640 px of content", int(class'CoopBatonPanel'.static.BarWidth(640.0)), 640);
}
