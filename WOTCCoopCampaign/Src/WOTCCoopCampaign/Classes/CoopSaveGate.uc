//---------------------------------------------------------------------------------------
//  FILE:    CoopSaveGate.uc
//  PURPOSE: Manual saves on the co-op client, the counterpart of CoopAutosaveMgr: the pause
//           menu's Save item is disabled with a reason, and a save screen that opens anyway
//           (a disabled list item still reports clicks) is closed at once. The same for the pause
//           menu's Load Game (a load leaves the host's campaign) and Change Difficulty (the change
//           stays in this machine's copy of the campaign): disabled with the same reason, and their
//           screens closed when the pause menu opens them anyway. The menu's Restart Mission (the first mission, the
//           final missions) is disabled with its own reason, and its row no longer starts the menu's restart question:
//           only the host's restart rebuilds the mission for every player (CoopLink.HostCloseForRestart).
//---------------------------------------------------------------------------------------
class CoopSaveGate extends UIScreenListener;

const NO_OPTION = -2;    // no row of the menu has this index (UIPauseMenu.OnChildClicked; -1 is an option it left out)

var localized string m_strHostSaves;
var localized string m_strHostRestarts;

event OnInit(UIScreen Screen)
{
	local UIPauseMenu Menu;
	local bool bLoad;

	if (!class'CoopAutosaveMgr'.static.IsCoopClient())
	{
		return;
	}
	Menu = UIPauseMenu(Screen);
	if (Menu != none)
	{
		if (DisableItem(Menu, Menu.m_optSave, m_strHostSaves))
		{
			`log("pause menu: save disabled on co-op client",, 'CoopCampaign');
		}
		bLoad = DisableItem(Menu, Menu.m_optLoad, m_strHostSaves);
		if (DisableItem(Menu, Menu.m_optChangeDifficulty, m_strHostSaves) || bLoad)
		{
			`log("pause menu: load and difficulty disabled on co-op client",, 'CoopCampaign');
		}
		// a disabled item still reports clicks: the menu's Restart Mission case must match no row
		if (DisableItem(Menu, Menu.m_optRestart, m_strHostRestarts))
		{
			Menu.m_optRestart = NO_OPTION;
			`log("pause menu: restart disabled on co-op client",, 'CoopCampaign');
		}
	}
	else if (Screen.IsA('UISaveGame'))
	{
		`log("save screen closed: co-op client (the host saves the campaign)",, 'CoopCampaign');
		Screen.CloseScreen();
	}
	else if ((Screen.IsA('UILoadGame') || UIShellDifficulty(Screen) != none) && Screen.Movie.Pres.ScreenStack.IsInStack(class'UIPauseMenu'))
	{
		`log(Screen.Class.Name @ "closed: co-op client (the pause menu opened it)",, 'CoopCampaign');
		Screen.CloseScreen();
	}
}

function bool DisableItem(UIPauseMenu Menu, int Option, string Reason)
{
	local UIListItemString Item;

	Item = Option >= 0 ? UIListItemString(Menu.List.GetItem(Option)) : none;
	if (Item == none)
	{
		return false;
	}
	Item.DisableListItem(Reason);
	return true;
}
