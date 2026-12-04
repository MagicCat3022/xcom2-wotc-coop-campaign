// The Host co-op button stands where the co-op tag stands while no tag shows (no guest, not hosting), and a gap under the
// widget while one does. The test has no HUD, so no tag shows.
// Break: CoopHostButton.ButtonY returns the widget's bottom with no widget (-1 plus the gap), or the old fixed y.
class CoopTest_HostButtonUnderTag extends CoopScriptTest;

function Run()
{
	ExpectInt("the widget's bottom with no tag", class'CoopBatonPanel'.static.BottomY(class'WorldInfo'.static.GetWorldInfo()), -1);
	ExpectInt("the host button with no tag", class'CoopHostButton'.static.ButtonY(class'WorldInfo'.static.GetWorldInfo()),
		class'CoopBatonPanel'.const.PanelY);
}
