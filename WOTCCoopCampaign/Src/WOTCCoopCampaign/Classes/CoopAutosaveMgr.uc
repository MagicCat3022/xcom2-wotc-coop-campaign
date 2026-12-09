//---------------------------------------------------------------------------------------
//  FILE:    CoopAutosaveMgr.uc
//  PURPOSE: Replaces XComAutosaveMgr (ModClassOverrides). Only the host saves the shared
//           campaign: on the co-op client autosaves and quicksaves do nothing.
//           A client that sent a merge state while it was saving crashed in a worker thread
//           ("FWriteHistoryObjects", XCom2.exe+0x4ce235 reading null+0xe0), reproduced in tests
//           "autosave-burst" and "client-send-then-save"; the host did not crash in the same
//           pattern. Its saves would not be loadable as the shared campaign anyway.
//           On the Avenger the base game autosaves only on a switch between the Avenger and the
//           Geoscape and after a mission: a host that crashed there lost every guest's changes since
//           then. The host also autosaves once a guest's batch has merged (AvengerTick). The game can
//           refuse a save for a moment (AllowSaving: a save list refresh, a fade), so the guests'
//           changes count as saved only when a save the host started before them has been written.
//---------------------------------------------------------------------------------------
class CoopAutosaveMgr extends XComAutosaveMgr config(CoopCampaign);

const AVENGER_QUIET_SECONDS = 5;      // host: no guest frame for this long before an Avenger autosave

var config int AvengerAutosaveSeconds; // host: at most one Avenger autosave for guests' changes this often; 0 = none
var config int GuestMerges;            // host: guests' batches merged in this game process
var config int SavedMerges;            // of those, the ones before the start of the last save written
var config int SavingMerges;           // GuestMerges when the running save started
var config int AutosavedAt;            // wall clock (CoopMissionLoading.ClockSeconds) of the last save written; 0 = none

static function bool IsCoopClient()
{
	return `XCOMNETMANAGER.HasClientConnection();
}

// Host, CoopSession: a guest's batch merged into the campaign.
static function GuestMerged()
{
	default.GuestMerges++;
}

// Host: a guest's batch merged that no written save holds, the last save was written AvengerAutosaveSeconds ago or
// more, no guest has an edit screen open (CoopActivity) and the baton is not on its way between players.
static function bool AvengerSaveDue()
{
	return default.AvengerAutosaveSeconds > 0 && default.GuestMerges > default.SavedMerges
		&& class'CoopDropWait'.static.Since(default.AutosavedAt) >= default.AvengerAutosaveSeconds
		&& !class'CoopActivity'.static.AnyGuestEditing() && !class'CoopSession'.static.BatonMoving();
}

// A save of this manager starts writing: the guests' batches merged so far are in it.
static function SaveStarting()
{
	default.SavingMerges = default.GuestMerges;
}

// A save of this manager has been written, or failed: a written save holds the batches merged before it started,
// not those merged during the write.
static function SaveWritten(bool bWasSuccessful)
{
	if (!bWasSuccessful)
	{
		return;
	}
	default.SavedMerges = Max(default.SavedMerges, default.SavingMerges);
	default.AutosavedAt = class'CoopMissionLoading'.static.ClockSeconds();
}

// CoopLink.Tick, every second. The host autosaves the game's own way (DoAutosave: the autosave slots, the player's
// autosave option, Ironman's save) once a guest's batch has merged, at most every AvengerAutosaveSeconds, at a rest
// point (AvengerSaveDue): no save running, no batch of the host's going out, no guest joining or loading, no resync,
// no edit screen here, no mission launch or Avenger flight (CoopEditGate), no Geoscape scan, and no guest frame for
// AVENGER_QUIET_SECONDS. A refused save is tried again on a later tick.
static function AvengerTick()
{
	local XGGeoscape Geoscape;
	local XComGameState_CampaignSettings Settings;
	local float SinceFrame;

	if (!class'CoopRole'.static.IsHost() || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none
		|| !AvengerSaveDue())
	{
		return;
	}
	Geoscape = `GAME.GetGeoscape();
	// a frame from the previous map has a later time than this map's clock: no guest frame on this map yet
	SinceFrame = class'CoopSession'.static.Now() - class'CoopSession'.default.LastRemoteFrameTime;
	if (`ONLINEEVENTMGR.SaveInProgress() || class'CoopSession'.default.bMergeInFlight || class'CoopSession'.default.bFlushScheduled
		|| class'CoopRoster'.static.GuestsJoining() || class'CoopResync'.default.bStarting || class'CoopResync'.default.bSendDue
		|| class'CoopEditGate'.static.IsEditing() || (Geoscape != none && Geoscape.IsScanning())
		|| (SinceFrame >= 0 && SinceFrame < AVENGER_QUIET_SECONDS))
	{
		return;
	}
	// the player's autosave option is off (Ironman saves anyway): nothing to try again each second
	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (!`AUTOSAVEMGR.AutosaveEnabled(Settings != none && Settings.bIronmanEnabled))
	{
		return;
	}
	`log("Avenger autosave: a guest's changes merged since the last autosave",, 'CoopCampaign');
	`AUTOSAVEMGR.DoAutosave();
}

function bool AutosaveEnabled(bool bIsIronman)
{
	if (IsCoopClient())
	{
		`log("autosave skipped: co-op client (the host saves the campaign)",, 'CoopCampaign');
		return false;
	}
	return super.AutosaveEnabled(bIsIronman);
}

// Logged so tests see when the host's autosave (the Ironman save in an Ironman campaign) is written.
function DoAutosave(delegate<XComOnlineEventMgr.WriteSaveGameComplete> AutoSaveCompleteCallback = none, optional bool bDebugSave, optional bool bPreMissionSave, optional bool bPostMissionSave, optional int PartialHistoryLength = -1)
{
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	`log("autosave requested ironman=" $ class'CoopHarness'.static.BoolStr(Settings != none && Settings.bIronmanEnabled)
		@ "tactical=" $ class'CoopHarness'.static.BoolStr(class'CoopSession'.static.InTactical()) @ "client=" $ class'CoopHarness'.static.BoolStr(IsCoopClient()),, 'CoopCampaign');
	if (!`ONLINEEVENTMGR.SaveInProgress())
	{
		SaveStarting();    // a save while one runs is refused (AllowSaving)
	}
	super.DoAutosave(AutoSaveCompleteCallback, bDebugSave, bPreMissionSave, bPostMissionSave, PartialHistoryLength);
}

// The completion of every save this manager starts (a refused save never gets here). Logged so tests see when a
// save was written.
function OnSaveGameComplete(bool bWasSuccessful)
{
	`log("save finished ok=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful),, 'CoopCampaign');
	SaveWritten(bWasSuccessful);
	super.OnSaveGameComplete(bWasSuccessful);
}

function DoQuicksave(delegate<XComOnlineEventMgr.WriteSaveGameComplete> QuicksaveCompleteCallback = none)
{
	if (IsCoopClient())
	{
		`log("quicksave skipped: co-op client (the host saves the campaign)",, 'CoopCampaign');
		if (QuicksaveCompleteCallback != none)
		{
			QuicksaveCompleteCallback(false);
		}
		return;
	}
	if (class'CoopRole'.static.CoopActive() && class'Engine'.static.GetEngine().IsMultiPlayerGame())
	{
		HostQuicksave(QuicksaveCompleteCallback);
		return;
	}
	super.DoQuicksave(QuicksaveCompleteCallback);
}

// The base refuses to quicksave while IsMultiPlayerGame(), which is true whenever the co-op connection is open
// (CoopLink). The co-op host saves the shared campaign, so it quicksaves as in single player: the base code
// without that check. Not while this machine is watching another player's turn (its history then trails
// the frames still being played back), in the middle of handing a turn over, or while an XCom turn waits for the
// players on their way (the rules stand outside the turn's phase; CoopTacticalRuleset.TurnPhase_CoopStartHold).
function HostQuicksave(delegate<XComOnlineEventMgr.WriteSaveGameComplete> QuicksaveCompleteCallback)
{
	local array<OnlineSaveGame> arrGames;
	local OnlineSaveGame kGame;
	local OnlineSaveGameDataMapping kData;
	local XComOnlineEventMgr EventMgr;
	local X2TacticalGameRuleset Rules;
	local XComGameState_CampaignSettings Settings;
	local int iSaveSlot;
	local bool bIsIronman;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	bIsIronman = Settings != none && Settings.bIronmanEnabled;
	Rules = `TACTICALRULES;
	if (!SavingEnabled() || bIsIronman || (Rules != none && (Rules.IsInState('PerformingReplay') || Rules.IsInState('TurnPhase_CoopHandoff')
		|| Rules.IsInState('TurnPhase_CoopAwait') || Rules.IsInState('TurnPhase_CoopStartHold'))))
	{
		`log("quicksave refused: ironman, saving disabled, or another player's turn",, 'CoopCampaign');
		if (QuicksaveCompleteCallback != none)
		{
			QuicksaveCompleteCallback(false);
		}
		return;
	}
	EventMgr = `ONLINEEVENTMGR;
	iSaveSlot = -1;
	EventMgr.GetSaveGames(arrGames);
	foreach arrGames(kGame)
	{
		foreach kGame.SaveGames(kData)
		{
			if (kData.SaveGameHeader.bIsQuicksave)
			{
				iSaveSlot = kData.SaveGameHeader.SaveID;
				break;
			}
		}
		if (iSaveSlot >= 0)
		{
			break;
		}
	}
	if (iSaveSlot < 0)
	{
		iSaveSlot = GetNextSaveID();
	}
	if (QuicksaveCompleteCallback != none)
	{
		SaveGameCompleteCallback = QuicksaveCompleteCallback;
	}
	`log("co-op host quicksave to slot" @ iSaveSlot,, 'CoopCampaign');
	SaveStarting();
	EventMgr.SaveGame(iSaveSlot, false, true, OnSaveGameComplete);
	EventMgr.SaveProfileSettings();
}
