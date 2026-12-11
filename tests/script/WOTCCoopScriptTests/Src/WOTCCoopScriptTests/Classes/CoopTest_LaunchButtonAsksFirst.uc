// The host's button under the last card of Squad Select, as the game makes it (UISquadSelect.CreateOrUpdateLaunchButton),
// goes through the question of the open previews first (UIScreenListener_CoopSquadAssign.HookLaunch, LaunchClicked):
// Launch, and Next Squad before the last squad of a mission of two, also once the game makes the button again. A
// button whose click another mod took keeps that click.
// Break: HookLaunch compares the button's click with the screen's functions directly ("Button.OnClickedDelegate ==
// Screen.OnLaunchMission" reads false), so a click launches with a preview open; or it takes any button's click.
class CoopTest_LaunchButtonAsksFirst extends CoopScriptTest;

function OtherModClick(UIButton Button) {}

function Run()
{
	local XComGameState Frame;
	local UISquadSelect SquadSelect;
	local UIScreenListener_CoopSquadAssign Listener;
	local delegate<UIButton.OnClickedDelegate> Asks, Other;

	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	HostRuleset();
	Frame = NewFrame();
	SquadSelect = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UISquadSelect');
	SquadSelect.XComHQ = AddSquadCampaign(Frame);
	Submit(Frame);
	SquadSelect.m_kSlotList = SquadSelect.Spawn(class'UIList_SquadEditor', SquadSelect);
	SquadSelect.m_kSlotList.bIsVisible = true;
	Listener = new class'UIScreenListener_CoopSquadAssign';
	Asks = Listener.LaunchClicked;
	Other = OtherModClick;

	// a mission of two squads, before its last squad: Next Squad
	SquadSelect.SquadCount = 2;
	SquadSelect.CreateOrUpdateLaunchButton();
	Listener.HookLaunch(SquadSelect);
	Expect(SquadSelect.LaunchButton.OnClickedDelegate == Asks, "Next Squad moves on with a preview open");

	// the last squad: the game makes the button again, as Launch
	SquadSelect.SquadCount = 1;
	SquadSelect.CreateOrUpdateLaunchButton();
	Listener.HookLaunch(SquadSelect);
	Expect(SquadSelect.LaunchButton.OnClickedDelegate == Asks, "Launch launches with a preview open");

	SquadSelect.LaunchButton.OnClickedDelegate = OtherModClick;
	Listener.HookLaunch(SquadSelect);
	Expect(SquadSelect.LaunchButton.OnClickedDelegate == Other, "the click another mod took is taken from it");
}
