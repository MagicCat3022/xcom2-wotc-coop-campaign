//---------------------------------------------------------------------------------------
//  FILE:    CoopPanelWatch.uc
//  PURPOSE: Test runs only: "@panelwatch SECONDS" logs ('CoopPanels'), for SECONDS seconds on this mission map while
//           the harness goes on with its next steps, in each frame that differs from the last one logged, whether
//           this copy watches another machine's turn (CoopTacticalRuleset.PerformingReplay, CoopWatchHUD), which
//           of the HUD's soldier panel, weapon and perks are shown, and whether the objective list's own clip is
//           shown and not faded out (an intro fade not yet run, CoopWatchHUD.EndFadeIns): "panels: watching=true
//           soldier=false weapon=false perks=false objectives=true". A panel shown for a single frame gets its line.
//           "@activeunits" logs the units whose visualizer is the active unit on this machine (XGUnit state 'Active',
//           which a soldier's selection sets and its deactivation ends): "active units: 412" or "active units: none".
//---------------------------------------------------------------------------------------
class CoopPanelWatch extends Actor;

var float EndAt;       // WorldInfo.RealTimeSeconds of the watch's end
var string Last;       // the last frame logged

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local CoopPanelWatch Watch;

	if (Left(Cmd, 11) ~= "panelwatch ")
	{
		Watch = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopPanelWatch');
		Watch.EndAt = Watch.WorldInfo.RealTimeSeconds + float(Mid(Cmd, 11));
		`log("panel watch begins:" @ Mid(Cmd, 11) @ "s",, 'CoopPanels');
		return true;
	}
	if (Cmd ~= "activeunits")
	{
		LogActiveUnits();
		return true;
	}
	return false;
}

static function LogActiveUnits()
{
	local XGUnit Unit;
	local string Ids;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'XGUnit', Unit)
	{
		if (Unit.IsActiveUnit())
		{
			Ids $= (Ids == "" ? "" : ",") $ Unit.ObjectID;
		}
	}
	`log("active units:" @ (Ids == "" ? "none" : Ids),, 'CoopPanels');
}

event Tick(float DeltaTime)
{
	local UITacticalHUD HUD;
	local UIPanel Objectives;
	local string Now;

	if (WorldInfo.RealTimeSeconds >= EndAt)
	{
		`log("panel watch ends",, 'CoopPanels');
		Destroy();
		return;
	}
	HUD = `PRES.GetTacticalHUD();
	if (HUD == none || !HUD.bIsInited)
	{
		return;
	}
	Objectives = HUD.m_kObjectivesControl;
	Now = "watching=" $ class'CoopHarness'.static.BoolStr(`TACTICALRULES.IsInState('PerformingReplay')
			&& class'CoopTacticalRuleset'.static.HandoffActive())
		@ "soldier=" $ class'CoopHarness'.static.BoolStr(HUD.m_kStatsContainer.bIsVisible)
		@ "weapon=" $ class'CoopHarness'.static.BoolStr(HUD.m_kInventory.bIsVisible)
		@ "perks=" $ class'CoopHarness'.static.BoolStr(HUD.m_kPerks.bIsVisible)
		@ "objectives=" $ class'CoopHarness'.static.BoolStr(Objectives != none && Objectives.bIsInited
			&& Objectives.Movie.GetVariableBool(string(Objectives.MCPath) $ "._visible")
			&& Objectives.Movie.GetVariableNumber(string(Objectives.MCPath) $ "._alpha") > 0);
	if (Now != Last)
	{
		Last = Now;
		`log("panels:" @ Now,, 'CoopPanels');
	}
}

defaultproperties
{
	bAlwaysTick=true
}
