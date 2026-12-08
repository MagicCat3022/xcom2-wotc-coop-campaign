// The co-op tag and panel show over the Avenger's screens, the Geoscape and the main menu, and hide over every other
// screen: the host, join and mods dialogs, a guest's after-action line-up, the game's dialogs, text input, alerts and
// the pause menu. (The loading overlay is no screen on the stack: CoopHUDScreen.PanelScreen checks it apart.)
// Break: CoopHUDScreen.ShowsOver accepts a dialog or leaves out a room screen.
class CoopTest_TagHidesOverModals extends CoopScriptTest;

function Run()
{
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIAvengerHUD'), "the Avenger HUD");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIFacilityGrid'), "the room grid");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIStrategyMap'), "the Geoscape");
	Expect(class'CoopHUDScreen'.static.ShowsOver(class'UIShell'), "the main menu");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'CoopHostScreen'), "the host dialog");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'CoopJoinScreen'), "the join dialog");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'CoopModsScreen'), "the mods dialog");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'CoopAfterActionView'), "a guest's after-action line-up");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'CoopLoadingScreen'), "the loading screen");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIDialogueBox'), "a dialog box");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIInputDialogue'), "a text input");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIAlert'), "an alert");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIPauseMenu'), "the pause menu");
	Expect(!class'CoopHUDScreen'.static.ShowsOver(class'UIArmory_MainMenu'), "the Armory");
}
