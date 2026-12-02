// A guest may not open the customization of another player's soldier: it is an edit screen of one soldier, as the
// Armory's are.
// Break: CoopGuestRights.Refusal checks the soldier's owner on Armory screens only: the guest changes the host's soldier.
class CoopTest_CustomizeOtherRefused extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit HostUnit;
	local UICustomize_Menu Screen;

	BatonPlayers(1);
	class'CoopGuestRights'.default.bHostDecidesCampaign = true;
	class'CoopEditGate'.default.EditScreens.Length = 0;
	class'CoopEditGate'.default.EditScreens.AddItem('UICustomize');
	class'CoopEditGate'.default.ViewScreens.Length = 0;
	class'CoopFollow'.default.bOpening = false;
	class'CoopFollow'.default.MirroredNames.Length = 0;
	Frame = NewFrame();
	AddSquadCampaign(Frame);
	HostUnit = AddUnit(Frame, 0);
	Submit(Frame);
	Screen = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UICustomize_Menu');
	Screen.UnitRef = HostUnit.GetReference();

	ExpectStr("the refusal", class'CoopGuestRights'.static.Refusal(Screen), "soldier " $ HostUnit.ObjectID $ " is not yours");
	Screen.Destroy();
}
