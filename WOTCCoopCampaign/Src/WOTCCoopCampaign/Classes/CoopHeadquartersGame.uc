//---------------------------------------------------------------------------------------
//  FILE:    CoopHeadquartersGame.uc
//  PURPOSE: Replaces XComHeadquartersGame (ModClassOverrides; the Avenger map ignores
//           "?game="). Behaves like the original unless the co-op client is entering the
//           Avenger with a history received from the host (CoopSession.bEnterAsMirror).
//           A plain "open Avenger_Root" treats the history as a return from tactical
//           and runs post-mission processing (dock Skyranger, squad cleanup...), which
//           adds frames and ObjectIDs the host does not have. The client instead takes
//           the loaded-save path, minus FinishLoadGame (there is no save file).
//           Also swaps in CoopStrategyRuleset (baton rules for submitted frames), holds
//           this machine's own queued popups for this Avenger map (CoopQueuedPopups), and keeps
//           a watcher's Geoscape clock paused every frame (CoopGeoWatch.HoldClock).
//---------------------------------------------------------------------------------------
class CoopHeadquartersGame extends XComHeadquartersGame;

// The XComHQ popup queue as this machine's own frames left it. Here, not in a class default: the callbacks are
// bound to this map's presentation layer, and the map must take them along when it goes.
var array<X2StrategyGameRulesetDataStructures.DynamicPropertySet> OwnPopups;
// The queue as the frames below a guest's first own frame left it (CoopOptimism): a rollback puts it back
var array<X2StrategyGameRulesetDataStructures.DynamicPropertySet> SavedOwnPopups;

simulated function class<X2GameRuleset> GetGameRulesetClass()
{
	return class'CoopStrategyRuleset';
}

function StartMatch()
{
	if (!class'CoopSession'.default.bEnterAsMirror)
	{
		super.StartMatch();
		return;
	}

	super(XComGameInfo).StartMatch();
	InitEarth();
	PlayerController.ClientSetOnlineStatus();

	class'CoopSession'.default.bEnterAsMirror = false;
	`log("entering Avenger as mirror, frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopCampaign');
	m_kGameCore = Spawn(class'XGStrategy', self);
	m_kGameCore.OnLoadedGame();
	class'CoopObjectiveRepair'.static.Repair("entering the Avenger as mirror");

	ModStartMatch();
}

event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	class'CoopGeoWatch'.static.HoldClock();
}
