//---------------------------------------------------------------------------------------
//  FILE:    CoopClockHandOver.uc
//  PURPOSE: What the Geoscape forces on the player who runs the clock, when that player is a guest. Only the
//           clock holder's Geoscape raises it (CoopGeoWatch), and only the host may carry it out:
//             - forced missions: a covert action's Chosen ambush (its alert opens UIMission_ChosenAmbush, whose
//               Launch starts the mission with the covert action's soldiers), a UFO that catches the Avenger
//               (UIUFOAttack) and a Chosen's attack on the Avenger (UIMission_ChosenAvengerAssault); the last two
//               open a Squad Select with no way back. Only the host builds a mission (CoopLink).
//             - the campaign's loss (PlayerLossAction: the doom timer, or an Avenger attack with nobody to send):
//               its 'XComLoss' event (the loss movie, then the end screens) runs only on the copy that runs the
//               action, so a guest's loss frame merged into the host's campaign would open nothing there.
//           Guest: closes the mission's popup as it opens, or drops the loss frame before it is submitted
//           (CoopStrategyRuleset); then names the mission or the loss to the host ("CoopForcedMission",
//           "CoopForcedLoss") and hands control back with its frames (CoopSession.GrantBaton).
//           Host: once it has control (and the mission site), opens the Geoscape and raises the same popup, which
//           its player launches with the game's own squad rules; or runs the loss, whose movie and end screens
//           play here, and the guest gets the lost campaign from it.
//           A plain listener; the hand-over state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopClockHandOver extends UIScreenListener config(CoopCampaign);

// runtime state (config only so the default may be written; never saved)
var config bool bInited;
var config int GuestMission;      // guest: ObjectID of the forced mission it hands over (0 = the loss)
var config int PendingMission;    // host: ObjectID of the mission site a guest handed over (0 = none)
var config bool bPendingLoss;     // host: a guest handed over the campaign's loss
var config int PendingFrom;       // host: that guest's slot
var config bool bEnteringMap;     // host: asked for the Geoscape for the mission
var config name WaitingFor;       // host: the screen the mission waits behind (logged once)

static function Init()
{
	local CoopClockHandOver Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopClockHandOver';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

event OnInit(UIScreen Screen)
{
	local int MissionID;
	local XComGameState_MissionSite Mission;

	Init();
	if (!class'CoopRoster'.static.GuestSide() || !class'CoopSession'.static.IsConnected())
	{
		return;
	}
	MissionID = ForcedMissionOf(Screen);
	if (MissionID <= 0)
	{
		return;
	}
	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(MissionID));
	`log("guest: forced mission" @ ((Mission != none) ? string(Mission.Class.Name) : "?") @ MissionID @ "raised by this copy's clock ("
		$ Screen.Class.Name $ "): the host launches it; handing it over with control",, 'CoopCampaign');
	Screen.CloseScreen();
	default.GuestMission = MissionID;
	`HQPRES.SetTimer(0.1f, false, nameof(GuestHandOver), new class'CoopClockHandOver');
}

// The mission site of a forced mission's popup, or 0.
static function int ForcedMissionOf(UIScreen Screen)
{
	if (UIAlert(Screen) != none && UIAlert(Screen).eAlertName == 'eAlert_ChosenAmbush')
	{
		return class'X2StrategyGameRulesetDataStructures'.static.GetDynamicIntProperty(UIAlert(Screen).DisplayPropertySet, 'MissionRef');
	}
	if (UIMission_ChosenAmbush(Screen) != none || UIMission_ChosenAvengerAssault(Screen) != none)
	{
		return UIMission(Screen).MissionRef.ObjectID;
	}
	if (UIUFOAttack(Screen) != none)
	{
		return UIUFOAttack(Screen).MissionRef.ObjectID;
	}
	return 0;
}

// CoopStrategyRuleset.SubmitGameStates, every frame of this copy: on a guest, frames that lose the campaign are
// dropped before they are submitted (so their 'XComLoss' movie never plays here) and the loss goes to the host.
// True when they were dropped.
static function bool GuestLossToHost(array<XComGameState> NewStates)
{
	local XComGameState NewState;
	local XComGameState_HeadquartersAlien AlienHQ, OldAlienHQ;
	local bool bLoses;

	if (!class'CoopRoster'.static.GuestSide() || !class'CoopSession'.static.IsConnected() || class'CoopSession'.default.bApplyingRemote)
	{
		return false;
	}
	foreach NewStates(NewState)
	{
		foreach NewState.IterateByClassType(class'XComGameState_HeadquartersAlien', AlienHQ)
		{
			OldAlienHQ = XComGameState_HeadquartersAlien(AlienHQ.GetPreviousVersion());
			bLoses = bLoses || (AlienHQ.bAlienFullGameVictory && (OldAlienHQ == none || !OldAlienHQ.bAlienFullGameVictory));
		}
	}
	if (!bLoses)
	{
		return false;
	}
	`log("guest: this copy's clock lost the campaign (" $ NewStates[0].GetContext().SummaryString()
		$ "): the frame is dropped; the host runs the loss with control",, 'CoopCampaign');
	foreach NewStates(NewState)
	{
		`XCOMHISTORY.CleanupPendingGameState(NewState);
	}
	default.GuestMission = 0;
	// after the submission returns: the grant submits the clock frame
	`HQPRES.SetTimer(0.1f, false, nameof(GuestHandOver), new class'CoopClockHandOver');
	return true;
}

// Guest: names the mission or the loss to the host, then grants control; the grant sends the frames that made
// the mission site first, and the host takes control once it has them.
function GuestHandOver()
{
	local array<byte> Params;

	if (default.GuestMission > 0)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.GuestMission, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopForcedMission", Params);
	}
	else
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopForcedLoss", Params);
	}
	if (class'CoopSession'.default.bHasBaton)
	{
		class'CoopSession'.static.GrantBaton(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	}
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Mission, Slot;

	if ((Command != "CoopForcedMission" && Command != "CoopForcedLoss") || class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	if (Command == "CoopForcedMission")
	{
		Mission = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopRole'.static.LiveGuest(Slot))
	{
		`log("host:" @ Command @ "of player" @ Slot @ "ignored: its connection is not live",, 'CoopCampaign');
		return;
	}
	if (Command == "CoopForcedMission")
	{
		default.PendingMission = Mission;
	}
	else
	{
		default.bPendingLoss = true;
	}
	default.PendingFrom = Slot;
	default.bEnteringMap = false;
	default.WaitingFor = '';
	`log("host: player" @ default.PendingFrom @ "handed over" @ (default.bPendingLoss ? "the campaign's loss" : "the forced mission " $ default.PendingMission)
		@ "from its clock",, 'CoopCampaign');
	if (`HQPRES == none)
	{
		`log("host: not on the Avenger; nothing is raised",, 'CoopCampaign');
		default.PendingMission = 0;
		default.bPendingLoss = false;
		return;
	}
	`HQPRES.SetTimer(1.0f, true, nameof(HostPoll), self);
}

// Host, every second while a hand-over is pending: control, then the mission site, then the Geoscape.
function HostPoll()
{
	local XComHQPresentationLayer HQPres;
	local XComGameState_MissionSite Mission;
	local UIScreen Top;

	HQPres = `HQPRES;
	if (default.PendingMission == 0 && !default.bPendingLoss)
	{
		HQPres.ClearTimer(nameof(HostPoll), self);
		return;
	}
	if (!class'CoopSession'.default.bHasBaton)
	{
		// the guest grants it along with the hand-over; ask only if no grant is on the way
		if (!class'CoopSession'.default.bGrantPending && !class'CoopSession'.default.bRequestSent)
		{
			class'CoopSession'.static.RequestBaton(true);
		}
		return;
	}
	if (default.bPendingLoss)
	{
		HQPres.ClearTimer(nameof(HostPoll), self);
		default.bPendingLoss = false;
		`log("host: the campaign is lost on player" @ default.PendingFrom $ "'s clock: running the loss here",, 'CoopCampaign');
		// as XGGeoscape does for a lost campaign: the Geoscape, then the loss (its movie, then the end screens)
		if (HQPres.ScreenStack.GetFirstInstanceOf(class'UIStrategyMap') == none)
		{
			HQPres.UIEnterStrategyMap();
		}
		class'X2StrategyElement_DefaultAlienAI'.static.PlayerLossAction();
		return;
	}
	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(default.PendingMission));
	if (Mission == none)
	{
		return;
	}
	Top = HQPres.ScreenStack.GetCurrentScreen();
	if (UIStrategyMap(Top) == none)
	{
		if (!default.bEnteringMap && (UIFacilityGrid(Top) != none || UIAvengerHUD(Top) != none || UIEventNotices(Top) != none))
		{
			default.bEnteringMap = true;
			HQPres.UIEnterStrategyMap();
		}
		else if (Top != none && Top.Class.Name != default.WaitingFor)
		{
			default.WaitingFor = Top.Class.Name;
			`log("host: the forced mission waits for the Geoscape (screen on top:" @ Top.Class.Name $ ")",, 'CoopCampaign');
		}
		return;
	}
	HQPres.ClearTimer(nameof(HostPoll), self);
	default.PendingMission = 0;
	RaisePopup(HQPres, Mission);
}

// What the guest's Geoscape did for the mission, without the events its frames already carried.
static function RaisePopup(XComHQPresentationLayer HQPres, XComGameState_MissionSite Mission)
{
	`log("host: forced mission" @ Mission.Class.Name @ Mission.ObjectID @ "from player" @ default.PendingFrom @ "raised here",, 'CoopCampaign');
	if (XComGameState_MissionSiteAvengerAttack(Mission) != none)
	{
		// XComGameState_MissionSiteAvengerAttack.DestinationReached and TriggerMissionPopup
		Mission.BeginInteraction();
		if (XComGameState_MissionSiteChosenAssault(Mission) != none)
		{
			HQPres.UIChosenAvengerAssaultMission(Mission);
		}
		else
		{
			HQPres.UIUFOAttack(Mission);
		}
	}
	else if (Mission.GetMissionSource().MissionPopupFn != none)
	{
		// XComGameState_CovertAction.AmbushPopup: the source's popup (the ambush alert, then UIMission_ChosenAmbush)
		Mission.GetMissionSource().MissionPopupFn(Mission);
		`GAME.GetGeoscape().Pause();
	}
}

defaultproperties
{
	ScreenClass = none;
}
