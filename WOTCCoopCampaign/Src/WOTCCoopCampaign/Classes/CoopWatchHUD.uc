//---------------------------------------------------------------------------------------
//  FILE:    CoopWatchHUD.uc
//  PURPOSE: The mission HUD of a machine that watches another machine's turn (CoopTacticalRuleset.PerformingReplay),
//           the same for a guest that enters a running mission as for a player who handed its turn over. The base
//           game's multiplayer hides the whole HUD on the other player's turn (XComPresentationLayer.UIEndTurn);
//           co-op keeps it up with the turn banner (CoopTurnBanner), the Chat button and the objectives, and leaves
//           out the soldier panel, its weapon and its perks: a watcher has no active unit
//           (XComTacticalController.ControllingUnitVisualizer and m_kActiveUnit, which only a unit's selection sets),
//           so each HUD update hides those panels (UITacticalHUD_SoldierInfo.UpdateStats,
//           UITacticalHUD_Inventory.Update, and UITacticalHUD_PerkContainer.UpdatePerks, which runs when m_kActiveUnit
//           changes) instead of showing the watcher's last soldier, until this machine's own turn selects a soldier.
//           A guest that enters a running mission gets the banner of the turn in progress from the host (its answer
//           to "CoopWatching", CoopTurnBanner.ShowRunningTurn), and its HUD without the panels' intro fades: the HUD
//           is built during the map's load, and the fades (UIPanel.AnimateIn, 0.05 s more per child) ran only once
//           the mission view was drawn, the objectives a second and the Chat button three seconds after it (run
//           20261201-140820-test_zzprobe, CoopProbe lines).
//           In a shared turn the players look at soldiers while another acts (CoopTacticalController.LookOnly): a grant
//           or a return of the token keeps the selection and its panels.
//           A plain Object.
//---------------------------------------------------------------------------------------
class CoopWatchHUD extends Object;

// CoopTacticalRuleset: this machine watches another machine's turn from now on; bEntering: it entered the mission
// this way (a guest's load of a running mission).
static function WatchBegins(bool bEntering)
{
	local XComTacticalController Controller;
	local UITacticalHUD HUD;

	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	// Hidden here, the panels came back a moment later, when the look-only input selected a soldier again: they blinked
	// after each action.
	if (!bEntering && class'CoopTactical'.static.SharedTurns() && class'CoopSharedTurn'.default.bTurnActive)
	{
		`log("watching: the selection and the soldier panel kept (shared turn)",, 'CoopHUD');
		return;
	}
	if (Controller == none)
	{
		return;
	}
	Controller.ControllingUnitVisualizer = none;
	Controller.ClearActiveUnit();
	HUD = XComPresentationLayer(Controller.Pres).GetTacticalHUD();
	if (HUD != none && HUD.bIsInited)
	{
		HUD.m_kStatsContainer.UpdateStats();
		HUD.m_kInventory.Update();
		HUD.m_kPerks.UpdatePerks();
		if (bEntering)
		{
			EndFadeIns(HUD);
		}
	}
	`log("watching: no active unit, the soldier panel, weapon and perks hidden"
		$ (bEntering ? "; HUD fades ended" : ""),, 'CoopHUD');
}

// Each shown panel of the HUD still fully transparent (an intro fade not yet run) at its own opacity, its fades
// removed.
static function EndFadeIns(UITacticalHUD HUD)
{
	local UIPanel Panel;

	foreach HUD.AllActors(class'UIPanel', Panel)
	{
		if (Panel.Screen == HUD && Panel.bIsInited && Panel.bIsVisible && Panel.Alpha > 0
			&& Panel.Movie.GetVariableNumber(string(Panel.MCPath) $ "._alpha") <= 0)
		{
			Panel.RemoveTweens();
			Panel.Movie.SetVariableNumber(string(Panel.MCPath) $ "._alpha", Panel.Alpha);
		}
	}
}
