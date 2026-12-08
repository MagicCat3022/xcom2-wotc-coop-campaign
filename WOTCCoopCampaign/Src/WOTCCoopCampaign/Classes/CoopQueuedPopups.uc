//---------------------------------------------------------------------------------------
//  FILE:    CoopQueuedPopups.uc
//  PURPOSE: A queued popup stays with the machine whose game queued it.
//           An alert the game cannot show at once (its player is on another screen) waits in
//           XComHQ.QueuedDynamicPopups with a callback bound to that machine's presentation layer or objects
//           (NewStaffAvailableCB, POIAlertCB, UISoldierCapturedCallback...). A merged XComHQ brings it to the
//           partner without the callback's object, and the partner's presentation layer raises queued popups on
//           the Avenger and the Geoscape like its own. A click there looks the function up on the alert itself and
//           stops the game: "Failed to find function NewStaffAvailableCB in UIAlert" (run
//           20261128-145309-test_monthend_guestclock). The game drops queued popups itself wherever their
//           machine's objects may be gone: on every load (XGStrategy, LoadingGame) and in a mission's start state.
//           Each machine keeps the queue its own frames left (CoopHeadquartersGame.OwnPopups). A merge that
//           brings an XComHQ is followed by a local frame that puts that queue back, so the partner's popups
//           never show here and this machine's own survive the partner's merges. Only the player whose game
//           queued a popup sees it and runs its callback, once. The queue is screen state like the seen flags:
//           the campaign fingerprint leaves it out, and every other XComHQ value still comes from the merge.
//---------------------------------------------------------------------------------------
class CoopQueuedPopups extends Object;

// A frame this machine made (CoopSession.OnNewGameState): the queue as its game left it.
static function NoteLocalFrame(XComGameState NewGameState)
{
	local CoopHeadquartersGame Game;
	local XComGameState_HeadquartersXCom XComHQ;

	Game = CoopHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game);
	if (Game == none)
	{
		return;
	}
	foreach NewGameState.IterateByClassType(class'XComGameState_HeadquartersXCom', XComHQ)
	{
		Game.OwnPopups = XComHQ.QueuedDynamicPopups;
	}
}

// A guest's first own frame (CoopOptimism) comes next: the queue its frames below left
static function SaveOwn()
{
	local CoopHeadquartersGame Game;

	Game = CoopHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game);
	if (Game != none)
	{
		Game.SavedOwnPopups = Game.OwnPopups;
	}
}

// A guest's own frames went out of the history (CoopOptimism.Rollback): a popup one of them queued goes with it
static function RestoreOwn()
{
	local CoopHeadquartersGame Game;

	Game = CoopHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game);
	if (Game == none)
	{
		return;
	}
	if (Game.OwnPopups.Length != Game.SavedOwnPopups.Length)
	{
		`log("queued popups: own back to" @ Game.SavedOwnPopups.Length @ "from" @ Game.OwnPopups.Length @ "after a rollback",, 'CoopCampaign');
	}
	Game.OwnPopups = Game.SavedOwnPopups;
}

// After a merge (CoopSession.OnReceiveMergeGameState): the partner's queue out, this machine's own back in.
static function KeepOwn(XComGameState InGameState)
{
	local CoopHeadquartersGame Game;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local int HQID, Dropped;

	Game = CoopHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game);
	if (Game == none)
	{
		return;
	}
	foreach InGameState.IterateByClassType(class'XComGameState_HeadquartersXCom', XComHQ)
	{
		HQID = XComHQ.ObjectID;
	}
	if (HQID == 0)
	{
		return;
	}
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetGameStateForObjectID(HQID));
	Dropped = XComHQ.QueuedDynamicPopups.Length;
	if (Dropped == 0 && Game.OwnPopups.Length == 0)
	{
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: keep own queued popups");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', HQID));
	XComHQ.QueuedDynamicPopups = Game.OwnPopups;
	class'CoopSession'.default.bApplyingRemote = true;    // this machine's screen state: never batched or sent
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'CoopSession'.default.bApplyingRemote = false;
	`log("queued popups: kept" @ Game.OwnPopups.Length @ "own, dropped" @ Dropped @ "from the partner",, 'CoopCampaign');
}
