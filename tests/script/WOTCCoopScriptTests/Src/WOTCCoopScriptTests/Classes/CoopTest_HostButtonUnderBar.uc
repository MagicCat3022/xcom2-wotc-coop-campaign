// The Host address button stands under the co-op bar, a gap below it, and not on the player panel that docks there:
// with no panel docked it is HOST_GAP under the bar, and the panel's top (the bar's bottom) is above it.
// Break: CoopHUDScreen.HostButtonY returns the bar's top or its bottom, or the old fixed y that the docked panel covers.
class CoopTest_HostButtonUnderBar extends CoopScriptTest;

function Run()
{
	local int Y, BarBottom;

	BarBottom = class'CoopBatonPanel'.const.PanelY + class'CoopBatonPanel'.const.PanelHeight;
	ExpectInt("the panel's top", class'CoopHUDScreen'.static.DockY(), BarBottom);
	Y = class'CoopHUDScreen'.static.HostButtonY(class'WorldInfo'.static.GetWorldInfo());
	ExpectInt("the host button with no panel docked", Y, BarBottom + class'CoopHUDScreen'.const.HOST_GAP);
}
