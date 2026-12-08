// A ping's label shows the player's name in the player's colour. The world message draws its text in the widget colour
// it is given and ignores a font tag in the text, so the label's widget colour must be the colour of the player's flag
// tag (CoopUnitFlag.OwnerColor) for players 1 and 2, whose colours the game has.
// Break: CoopPingMark.LabelColor returns eColor_Xcom (run 20261207-221623-test_clips_mission: Bob's label in cyan).
class CoopTest_PingLabelColor extends CoopScriptTest;

function Run()
{
	local int Slot;

	for (Slot = 0; Slot < 2; Slot++)
	{
		ExpectStr("player " $ (Slot + 1) $ "'s ping label colour",
			Caps(class'UIUtilities_Colors'.static.ConvertWidgetColorToHTML(EWidgetColor(class'CoopPingMark'.static.LabelColor(Slot)))),
			Caps(class'CoopUnitFlag'.static.OwnerColor(Slot)));
	}
}
