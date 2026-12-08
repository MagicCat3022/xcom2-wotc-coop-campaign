//---------------------------------------------------------------------------------------
//  FILE:    CoopDebrief.uc
//  PURPOSE: A guest's post-mission screens on its Avenger: the game's own, read-only, in the order the host's game
//           shows them: the after-action line-up (CoopAfterActionView), the loot recovered (CoopLootRecoveredView) and
//           the rewards recap (CoopRewardsRecapView). The host's game runs them alone (CoopLink.HostCloseForReturn
//           closes the connection first), and the host's campaign, which the guest gets on its way back, holds what
//           they show from the strategy start the return made (ReturnHQ): the host's Continue on its own line-up takes
//           the dead and the captured out of the squad, and the end of its sequence clears XComHQ's mission. The
//           screens show once the Avenger's base view is on top of the screen stack (Tick): a screen pushed under that
//           view would stay hidden. Nothing is written: the game's screens submit their frames, which only the host's
//           may do; the guest's end the sequence with the half of XComHQPresentationLayer.ExitPostMissionSequence that
//           changes no history (Finish).
//           Until the host's post-mission screens end (ExitPostMissionSequence clears XComHQ.MissionRef), the status
//           line says that the guest waits for the host (WaitText).
//           The screens stay unread until the guest ends them (bUnread): the Avenger reloads when any player joins,
//           rejoins or resyncs (CoopEnterAvenger has no slot filter), and the reload shows unread screens again while the
//           history's BattleData is still their mission (Arm). A guest that leaves the session forgets them (Forget):
//           another campaign can reuse the mission's ObjectID.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopDebrief extends Object config(CoopCampaign);

var config bool bPending;   // guest: back from a mission; the screens wait for the Avenger
var config bool bToShow;    // guest: the screens wait for the Avenger's base view
var config bool bWaiting;   // guest: the host is still in its post-mission screens
var config bool bUnread;    // guest: the screens came and the player has not ended them
var config int Mission;     // the BattleData's ObjectID of the screens' mission

// Guest, the host's campaign just received (CoopTacticalNet.EnterAvengerAsGuest): the screens show on the Avenger that
// opens after a return, and after a reload while the player has not ended the ones of the current mission. A return
// marks them unread at once: a reload before the Avenger is up (GuestOnAvenger) is no return anymore.
static function Arm(bool bReturn)
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (bReturn && BattleData != none)
	{
		default.bUnread = true;
		default.Mission = BattleData.ObjectID;
	}
	default.bPending = bReturn || (default.bUnread && BattleData != none && BattleData.ObjectID == default.Mission);
	default.bToShow = false;
}

// Guest, its Avenger up with the host's campaign (CoopHUDScreen.Ensure): after a mission, the screens wait for the
// base view.
static function GuestOnAvenger()
{
	if (!default.bPending || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	default.bPending = false;
	default.bWaiting = true;
	default.bToShow = true;
	default.bUnread = true;
	`log("debrief: the post-mission screens of mission" @ default.Mission @ "wait for the Avenger's base view",, 'CoopDebrief');
}

// The player ended the screens (Finish).
static function Closed()
{
	default.bUnread = false;
}

// This guest's session ends (CoopLink.GuestStop, a join to another host, CoopLeaving.HostQuit): the screens it had not
// ended are of a campaign it has left. A new campaign can reuse the mission's ObjectID, so the mission goes too.
static function Forget()
{
	default.bUnread = false;
	default.Mission = 0;
}

// Each second (CoopLink.Tick): the line-up once the Avenger's base view is on top.
static function Tick()
{
	local XComHQPresentationLayer Pres;
	local UIScreen Top;

	if (!default.bToShow || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	Pres = `HQPRES;
	Top = Pres.ScreenStack.GetCurrentScreen();
	if (UIFacilityGrid(Top) == none && UIAvengerHUD(Top) == none)
	{
		return;
	}
	default.bToShow = false;
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopAfterActionView', Pres));
}

// XComHQ at the strategy start the return made: the squad of the mission, the dead and the captured with it, and the
// mission. The history's start state is that strategy start (the host's campaign begins there).
static function XComGameState_HeadquartersXCom ReturnHQ()
{
	return XComGameState_HeadquartersXCom(`XCOMHISTORY.GetGameStateForObjectID(`XCOMHQ.ObjectID, eReturnType_Reference,
		`XCOMHISTORY.FindStartStateIndex()));
}

// The version of an object the history held before this one, read by history index: GetPreviousGameStateForObject
// gave none on guests, whose history is the host's campaign (it does not cross the history's archive boundary,
// SDK/XComGameStateHistory.uc:399-405; runs of 2026-12-08: "Accessed None 'HQ' in CoopLootRecoveredView:LootHQ", "Accessed
// None 'ResHQ' in CoopRewardsRecapView:RecapHQ"). None when there is none.
static function XComGameState_BaseObject OlderVersion(XComGameState_BaseObject Version)
{
	return `XCOMHISTORY.GetGameStateForObjectID(Version.ObjectID,, Version.GetParentGameState().HistoryIndex - 1);
}

// The guest's line-up, loot or rewards recap is on its screen stack
static function bool ScreensUp()
{
	local UIScreenStack Stack;

	Stack = `SCREENSTACK;
	return Stack != none && (Stack.IsInStack(class'CoopAfterActionView') || Stack.IsInStack(class'CoopLootRecoveredView')
		|| Stack.IsInStack(class'CoopRewardsRecapView'));
}

// One of the guest's line-up, loot or rewards recap: they show the host's campaign and change nothing, so they are no
// edit screen (CoopEditGate) and ask for no control
static function bool IsGuestScreen(UIScreen Screen)
{
	return CoopAfterActionView(Screen) != none || CoopLootRecoveredView(Screen) != none || CoopRewardsRecapView(Screen) != none;
}

// The last screen's Continue: what XComHQPresentationLayer.ExitPostMissionSequence does for the picture and the sound
// (the matinee's end, the post-mission set hidden, the base view's music and screens). Its frames ("Clear Mission ID"
// and the events) are the host's.
static function Finish(string After)
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	`XCOMGRI.DoRemoteEvent('PostMissionDone');
	`GAME.GetGeoscape().m_kBase.SetPostMissionSequenceVisibility(false);
	`XSTRATEGYSOUNDMGR.PlayBaseViewMusic();
	Pres.ClearToFacilityMainMenu();
	Closed();
	`log("debrief: post-mission screens ended after the" @ After,, 'CoopDebrief');
}

// On the Avenger: HostWait. "" elsewhere.
static function string WaitText()
{
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return "";
	}
	return HostWait();
}

// "Waiting for Ann to finish reviewing the mission." while the host is in its post-mission screens after the screens'
// mission. Once the host's XComHQ has no mission, "" for good (logged once): the host's next launch sets one again.
static function string HostWait()
{
	if (!default.bWaiting)
	{
		return "";
	}
	if (`XCOMHQ.MissionRef.ObjectID == 0)
	{
		default.bWaiting = false;
		`log("debrief:" @ class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			@ "is back on the Avenger",, 'CoopDebrief');
		return "";
	}
	return "Waiting for" @ class'CoopChat'.static.Escape(class'CoopRoster'.static.DisplayName(
		class'XComGameState_CoopCampaign'.const.SLOT_HOST)) @ "to finish reviewing the mission.";
}

// The status line's (CoopStatusLine): the wait, once the guest's own post-mission screens are over
static function string StatusLine()
{
	return ScreensUp() ? "" : WaitText();
}
