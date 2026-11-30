// The co-op player panel shows over the Avenger, the Geoscape and the main menu, and hides over the screens whose
// space it takes: the Armory, Squad Select, the pause menu (CoopHUDScreen.ShowsOver, the top screen's class).
// Break: ShowsOver accepts every screen, or drops one of the four it shows over.
class CoopTest_PlayerPanelScreens extends CoopScriptTest;

function Run()
{
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIFacilityGrid'), "hidden over the Avenger's room grid");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIAvengerHUD'), "hidden over the Avenger HUD");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIStrategyMap'), "hidden over the Geoscape");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIFinalShell'), "hidden over the main menu");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIArmory_MainMenu'), "shown over the Armory");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UISquadSelect'), "shown over Squad Select");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIPauseMenu'), "shown over the pause menu");
}
