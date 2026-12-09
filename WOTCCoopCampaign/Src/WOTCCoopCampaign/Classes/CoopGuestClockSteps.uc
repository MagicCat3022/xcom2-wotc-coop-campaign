//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestClockSteps.uc
//  PURPOSE: Harness commands for forced missions and campaign ends that the Geoscape of the player in control
//           raises (tests/test_guestclock.py): a covert action that is ambushed, the clock run by that player
//           until control leaves it, waits for a screen or the campaign's end, and the launch buttons of the
//           forced mission screens and their Squad Select. A wait holds the harness's step list (CoopHarness.WaitKind,
//           as CoopSoakSteps does) and goes on with the harness's own "wait" event. Result lines use the
//           'CoopClock' tag.
//---------------------------------------------------------------------------------------
class CoopGuestClockSteps extends Actor;

var CoopHarness Harness;
var name WaitKind;
var array<string> WaitClasses;
var float WaitLeft;
var array<name> SeenScreens;

static function CoopGuestClockSteps EnsureSpawned(Actor Spawner)
{
	local CoopGuestClockSteps Steps;

	foreach Spawner.AllActors(class'CoopGuestClockSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopGuestClockSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local WorldInfo World;
	local array<string> Args;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (Cmd ~= "covert ambush")
	{
		// holder, on the Avenger: the first covert action with soldier slots, staffed with ready soldiers of
		// alternating owners (0, 1, ...), started, with its ambush risk set to occur and its end one hour ahead
		CovertAmbush();
	}
	else if (Cmd ~= "covertstate")
	{
		LogCovertActions();
	}
	else if (Cmd ~= "holdclock" || Left(Cmd, 10) ~= "holdclock ")
	{
		// "@holdclock [SECONDS]" (the player in control): runs the Geoscape as a player does (the map, the scan,
		// alerts answered, report screens closed) until control has left this copy; a forced mission screen raised
		// here is left open and logged
		EnsureSpawned(World).StartWait('HoldClock', "", (Len(Cmd) > 10) ? float(Mid(Cmd, 10)) : 600.0f);
	}
	else if (Left(Cmd, 14) ~= "waitgeoscreen ")
	{
		// "@waitgeoscreen CLASS[,CLASS] [SECONDS]": a screen of one of these classes (or a subclass) is on the
		// stack; alerts on top are answered as a player does (Confirm), the Geoscape clock is left alone
		Args = SplitString(Mid(Cmd, 14), " ", true);
		EnsureSpawned(World).StartWait('GeoScreen', Args[0], (Args.Length > 1) ? float(Args[1]) : 240.0f);
	}
	else if (Cmd ~= "waitcampaignover" || Left(Cmd, 17) ~= "waitcampaignover ")
	{
		// "@waitcampaignover [SECONDS]": either side has won the campaign in this copy's history
		EnsureSpawned(World).StartWait('CampaignOver', "", (Len(Cmd) > 17) ? float(Mid(Cmd, 17)) : 300.0f);
	}
	else if (Cmd ~= "forcedlaunch")
	{
		// the Launch button of the forced mission's screen on top (UIMission and its subclasses: ambush, Chosen
		// assault; and UIUFOAttack), as a click does. Alerts over it are confirmed first, as a player does (a
		// mission with a SITREP raises the SITREP intro over its screen once per campaign: UIMission.UpdateSitreps).
		// CoopLaunchSteps' @missionlaunch handles a Geoscape launch.
		MissionLaunch();
	}
	else if (Cmd ~= "launchsquad")
	{
		// the Launch button of Squad Select, as a click does
		LaunchSquad();
	}
	else
	{
		return false;
	}
	return true;
}

static function CovertAmbush()
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_CovertAction Action, Pick;
	local XComGameState_StaffSlot Slot;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersResistance ResHQ;
	local XComGameState_Unit Unit;
	local array<XComGameState_Unit> Soldiers;
	local array<int> Owners, Units;
	local StaffUnitInfo UnitInfo;
	local CovertActionRisk Risk;
	local X2CovertActionRiskTemplate RiskTemplate;
	local int i, j, Best, Count, Want, Filled, Candidates;
	local bool bFound;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsSoldier() && Unit.IsAlive() && Unit.GetStatus() == eStatus_Active && XComHQ.Crew.Find('ObjectID', Unit.ObjectID) != INDEX_NONE)
		{
			Soldiers.AddItem(Unit);
		}
	}
	// the action whose soldier slots the most soldiers can fill (slots can require a rank or a class)
	Best = 0;
	foreach History.IterateByClassType(class'XComGameState_CovertAction', Action)
	{
		if (Action.bStarted || Action.bCompleted || Action.GetFaction() == none || !Action.GetFaction().bMetXCom)
		{
			continue;
		}
		Candidates++;
		Count = 0;
		for (i = 0; i < Action.StaffSlots.Length; i++)
		{
			Slot = Action.GetStaffSlot(i);
			if (Slot == none || !Slot.IsSoldierSlot())
			{
				continue;
			}
			for (j = 0; j < Soldiers.Length; j++)
			{
				UnitInfo.UnitRef = Soldiers[j].GetReference();
				if (Slot.ValidUnitForSlot(UnitInfo))
				{
					Count++;
					break;
				}
			}
		}
		if (Count > Best)
		{
			Best = Count;
			Pick = Action;
		}
	}
	if (Pick == none)
	{
		`log("covert: no covert action with soldier slots (" $ Candidates @ "of met factions," @ Soldiers.Length @ "ready soldiers)",, 'CoopClock');
		return;
	}
	// staff: owner 0, then 1, then 0 ... as long as such soldiers are left
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: covert action staff");
	Filled = 0;
	for (i = 0; i < Pick.StaffSlots.Length; i++)
	{
		Slot = Pick.GetStaffSlot(i);
		if (Slot == none || !Slot.IsSoldierSlot())
		{
			continue;
		}
		Want = Filled % 2;
		Unit = TakeSoldier(Soldiers, Want, Slot);
		if (Unit == none)
		{
			Unit = TakeSoldier(Soldiers, 1 - Want, Slot);
		}
		if (Unit == none)
		{
			Unit = TakeSoldier(Soldiers, class'CoopOwnership'.const.NO_OWNER, Slot);
		}
		if (Unit == none)
		{
			continue;
		}
		UnitInfo.UnitRef = Unit.GetReference();
		Slot = XComGameState_StaffSlot(NewGameState.ModifyStateObject(class'XComGameState_StaffSlot', Slot.ObjectID));
		Slot.FillSlot(UnitInfo, NewGameState);
		Owners.AddItem(class'CoopOwnership'.static.OwnerOf(Unit));
		Units.AddItem(Unit.ObjectID);
		Filled++;
	}
	`GAMERULES.SubmitGameState(NewGameState);
	Pick = XComGameState_CovertAction(History.GetGameStateForObjectID(Pick.ObjectID));
	Pick.StartAction();

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: covert action ambushed");
	Action = XComGameState_CovertAction(NewGameState.ModifyStateObject(class'XComGameState_CovertAction', Pick.ObjectID));
	for (i = 0; i < Action.Risks.Length; i++)
	{
		Action.Risks[i].bOccurs = Action.Risks[i].RiskTemplateName == 'CovertActionRisk_Ambush';
		bFound = bFound || Action.Risks[i].bOccurs;
	}
	if (!bFound)
	{
		Risk.RiskTemplateName = 'CovertActionRisk_Ambush';
		Risk.ChanceToOccur = 100;
		Risk.bOccurs = true;
		Action.Risks.AddItem(Risk);
	}
	Action.NegatedRisks.RemoveItem('CovertActionRisk_Ambush');
	Action.EndDateTime = `STRATEGYRULES.GameTime;
	class'X2StrategyGameRulesetDataStructures'.static.AddHours(Action.EndDateTime, 1);
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	if (!ResHQ.CanCovertActionsBeAmbushed())
	{
		ResHQ = XComGameState_HeadquartersResistance(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersResistance', ResHQ.ObjectID));
		ResHQ.bPreventCovertActionAmbush = false;
		ResHQ.bCovertActionSafeguardActive = false;
	}
	`GAMERULES.SubmitGameState(NewGameState);

	RiskTemplate = X2CovertActionRiskTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate('CovertActionRisk_Ambush'));
	`log("covert id=" $ Pick.ObjectID @ Pick.GetMyTemplateName() @ "slots=" $ Filled @ "owners=" $ IntList(Owners) @ "units=" $ IntList(Units)
		@ "started=" $ class'CoopHarness'.static.BoolStr(Pick.bStarted)
		@ "ambushAvailable=" $ class'CoopHarness'.static.BoolStr(RiskTemplate != none && RiskTemplate.IsRiskAvailableFn(Pick.GetFaction()))
		@ "end=" $ class'CoopHarness'.static.DateStr(Action.EndDateTime),, 'CoopClock');
}

// A soldier of this owner that the slot takes, removed from the list; none if there is none.
static function XComGameState_Unit TakeSoldier(out array<XComGameState_Unit> Soldiers, int OwnerSlot, XComGameState_StaffSlot Slot)
{
	local XComGameState_Unit Unit;
	local StaffUnitInfo UnitInfo;
	local int i;

	for (i = 0; i < Soldiers.Length; i++)
	{
		UnitInfo.UnitRef = Soldiers[i].GetReference();
		if (class'CoopOwnership'.static.OwnerOf(Soldiers[i]) == OwnerSlot && Slot.ValidUnitForSlot(UnitInfo))
		{
			Unit = Soldiers[i];
			Soldiers.Remove(i, 1);
			return Unit;
		}
	}
	return none;
}

static function string IntList(array<int> Values)
{
	local string S;
	local int Value;

	foreach Values(Value)
	{
		S $= (S == "" ? "" : ",") $ Value;
	}
	return "[" $ S $ "]";
}

// Every started covert action and the HQ's ambush flag, for comparing the two copies.
static function LogCovertActions()
{
	local XComGameState_CovertAction Action;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_MissionSite Mission;
	local int Ambushes;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_CovertAction', Action)
	{
		if (Action.bStarted)
		{
			`log("covertstate id=" $ Action.ObjectID @ Action.GetMyTemplateName() @ "completed=" $ class'CoopHarness'.static.BoolStr(Action.bCompleted)
				@ "ambushed=" $ class'CoopHarness'.static.BoolStr(Action.bAmbushed) @ "ambushPopup=" $ class'CoopHarness'.static.BoolStr(Action.bNeedsAmbushPopup),, 'CoopClock');
		}
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Source == 'MissionSource_ChosenAmbush')
		{
			Ambushes++;
		}
	}
	`log("covertstate waitingForAmbush=" $ class'CoopHarness'.static.BoolStr(XComHQ.bWaitingForChosenAmbush) @ "ambushMissions=" $ Ambushes,, 'CoopClock');
}

static function MissionLaunch()
{
	local UIScreen Top, Confirmed;

	Top = `SCREENSTACK.GetCurrentScreen();
	// an alert that stays open after its confirm would loop forever
	while (UIAlert(Top) != none && Top != Confirmed)
	{
		`log("missionlaunch: alert=" $ UIAlert(Top).eAlertName @ "confirmed",, 'CoopClock');
		Confirmed = Top;
		UIAlert(Top).OnConfirmClicked(none);
		Top = `SCREENSTACK.GetCurrentScreen();
	}
	if (UIMission(Top) != none)
	{
		`log("missionlaunch" @ Top.Class.Name @ "mission=" $ UIMission(Top).MissionRef.ObjectID,, 'CoopClock');
		UIMission(Top).OnLaunchClicked(none);
	}
	else if (UIUFOAttack(Top) != none)
	{
		// not a UIMission: a UIX2SimpleScreen with its own Launch button
		`log("missionlaunch" @ Top.Class.Name @ "mission=" $ UIUFOAttack(Top).MissionRef.ObjectID,, 'CoopClock');
		UIUFOAttack(Top).OnLaunchClicked(none);
	}
	else
	{
		`log("missionlaunch: no mission screen on top (" $ ((Top != none) ? string(Top.Class.Name) : "none") $ ")",, 'CoopClock');
	}
}

static function LaunchSquad()
{
	local UISquadSelect Screen;

	Screen = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	if (Screen == none)
	{
		`log("launchsquad: no Squad Select",, 'CoopClock');
		return;
	}
	`log("launchsquad squad=" $ `XCOMHQ.Squad.Length @ "canLaunch=" $ class'CoopHarness'.static.BoolStr(Screen.CanLaunchMission()),, 'CoopClock');
	Screen.OnLaunchMission(none);
}

function StartWait(name Kind, string Classes, float Seconds)
{
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	WaitKind = Kind;
	WaitClasses = SplitString(Classes, ",", true);
	WaitLeft = Seconds;
	SeenScreens.Length = 0;
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local bool bMet;

	if (WaitKind == 'HoldClock')
	{
		bMet = PollHoldClock();
	}
	else if (WaitKind == 'GeoScreen')
	{
		bMet = PollGeoScreen();
	}
	else if (WaitKind == 'CampaignOver')
	{
		bMet = class'UIScreenListener_CoopCampaignEnd'.static.CampaignOver();
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		`log("wait" @ WaitKind @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(WaitKind)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		WaitKind = '';
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// Logs each screen class once while a wait runs.
function NoteScreen(UIScreen Screen, string Prefix)
{
	if (SeenScreens.Find(Screen.Class.Name) == INDEX_NONE)
	{
		SeenScreens.AddItem(Screen.Class.Name);
		`log(Prefix @ Screen.Class.Name $ ((UIAlert(Screen) != none) ? " alert=" $ UIAlert(Screen).eAlertName : "")
			@ "baton=" $ class'CoopHarness'.static.BoolStr(class'CoopSession'.default.bHasBaton),, 'CoopClock');
	}
}

static function bool IsForcedMissionScreen(UIScreen Screen)
{
	return UIMission(Screen) != none || UIUFOAttack(Screen) != none || UISquadSelect(Screen) != none;
}

// One stage per call, as @geotime does; met once this copy no longer holds control.
function bool PollHoldClock()
{
	local XGGeoscape Geoscape;
	local UIScreen Top;

	if (!class'CoopSession'.default.bHasBaton)
	{
		`log("holdclock: control left this copy",, 'CoopClock');
		return true;
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	// a screen pushed but not yet loaded by Flash: its screen listeners (CoopClockHandOver closes a forced mission's
	// popup) see it only at its OnInit (UIMovie.FlashRaiseInit), and a poll before that would note a screen they close
	if (Top == none || !Top.bIsInited)
	{
		return false;
	}
	NoteScreen(Top, "holdclock screen");
	Geoscape = `GAME.GetGeoscape();
	if (IsForcedMissionScreen(Top))
	{
		return false;    // a forced mission is up on this copy: left for the player who launches it
	}
	if (UIStrategyMap(Top) != none)
	{
		if (!Geoscape.IsScanning() && UIStrategyMap(Top).m_eUIState != eSMS_Flight)
		{
			Geoscape.FastForward();
		}
	}
	else if (UIAvengerHUD(Top) != none || UIFacilityGrid(Top) != none || UIEventNotices(Top) != none)
	{
		`HQPRES.UIEnterStrategyMap();
	}
	else if (UIAlert(Top) != none)
	{
		`log("holdclock alert=" $ UIAlert(Top).eAlertName,, 'CoopClock');
		if (UIAlert(Top).CanBackOut())
		{
			UIAlert(Top).OnCancelClicked(none);
		}
		else
		{
			UIAlert(Top).OnConfirmClicked(none);
		}
	}
	else if (UIRedScreen(Top) != none || UIX2SimpleScreen(Top) != none)
	{
		`log("holdclock closed=" $ Top.Class.Name,, 'CoopClock');
		Top.CloseScreen();
	}
	return false;
}

function bool PollGeoScreen()
{
	local UIScreenStack Stack;
	local UIScreen Top;
	local string ClassName;
	local int i;

	Stack = `SCREENSTACK;
	Top = Stack.GetCurrentScreen();
	if (Top != none)
	{
		NoteScreen(Top, "waitgeoscreen screen");
	}
	for (i = 0; i < Stack.Screens.Length; i++)
	{
		foreach WaitClasses(ClassName)
		{
			if (Stack.Screens[i].IsA(name(ClassName)))
			{
				`log("waitgeoscreen found" @ Stack.Screens[i].Class.Name,, 'CoopClock');
				return true;
			}
		}
	}
	while (UIRedScreen(Top) != none)
	{
		Top.CloseScreen();
		Top = Stack.GetCurrentScreen();
	}
	if (UIAlert(Top) != none)
	{
		`log("waitgeoscreen alert=" $ UIAlert(Top).eAlertName @ "confirmed",, 'CoopClock');
		UIAlert(Top).OnConfirmClicked(none);
	}
	return false;
}
