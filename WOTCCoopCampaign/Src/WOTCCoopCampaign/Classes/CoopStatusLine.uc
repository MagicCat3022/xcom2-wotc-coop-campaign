//---------------------------------------------------------------------------------------
//  FILE:    CoopStatusLine.uc
//  PURPOSE: What this machine waits for, as one or more lines of text (CoopWaitPanel's box: under the turn counter in a
//           mission, under the co-op widget on the Avenger): a player who is away (CoopDropWait), the host who left, a
//           history on its way, the guests the host waits for on the Avenger, a guest's wait for the host's mission
//           summary (CoopDebrief), a turn being handed over, a save before the next map, the host ending a mission a
//           guest's turn ended. Each wait that can last more than a few seconds has a line. A shared turn's own state
//           (who acts, who is ready) is not a wait: it stays on the turn counter (CoopTurnCounter). "" = nothing to show.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopStatusLine extends Object config(CoopCampaign);

const PIECE_BYTES = 608;         // bytes of history per piece (XComGameStateNetworkManager's pieces, as measured)
const PROGRESS_MIN_PIECES = 2048;
const PROGRESS_STALE_SECONDS = 30;
const HANDOFF_SHOW_SECONDS = 2;

var config int ProgressDone, ProgressTotal, ProgressAt;   // the last "CoopHistoryMark" this machine received
var config bool bInHandoff;      // the ruleset hands a turn over (TacticalLine saw it)
var config int HandoffSince;     // wall clock that handoff began
var config bool bTransferSave;   // CoopAction_TransferToNewMission waits for a save before the next map
var config string LastLogged;

// CoopTacticalNet: a batch of a history arrived; Done of Total pieces are in.
static function NoteProgress(int Done, int Total)
{
	default.ProgressDone = Done;
	default.ProgressTotal = Total;
	default.ProgressAt = class'CoopMissionLoading'.static.ClockSeconds();
}

static function string Megabytes(int Pieces)
{
	local int Tenths;

	Tenths = Pieces * (PIECE_BYTES / 8) / (100000 / 8);
	return (Tenths / 10) $ "." $ (Tenths % 10);
}

// How much of the host's campaign has arrived, 0 to 1; -1 while no transfer is counted (Progress).
static function float Fraction()
{
	if (Progress() == "")
	{
		return -1.0;
	}
	return float(default.ProgressDone) / float(default.ProgressTotal);
}

// "3.1 of 9.8 MB" while a large history arrives; "" otherwise.
static function string Progress()
{
	if (default.ProgressTotal < PROGRESS_MIN_PIECES || default.ProgressDone >= default.ProgressTotal
		|| class'CoopDropWait'.static.Since(default.ProgressAt) > PROGRESS_STALE_SECONDS)
	{
		return "";
	}
	return Megabytes(default.ProgressDone) @ "of" @ Megabytes(default.ProgressTotal) @ "MB";
}

// Guest: the host left and this machine tries to reconnect, with no time limit (the loading screen's Stop waiting ends it).
static function bool HostLeft()
{
	return class'CoopRoster'.static.GuestSide() && class'CoopLink'.default.bReconnecting && class'CoopMissionLoading'.default.bHostLeft;
}

// "Ann went to the main menu. Connection lost 2:31 ago. Reconnecting...": how the host left (BeginHostLeft always names
// it) and the time since the connection was lost.
static function string HostLeftLine()
{
	return class'CoopMissionLoading'.default.LeftReason $ "." @ "Connection lost"
		@ class'CoopDropWait'.static.MinSec(class'CoopLink'.static.LostFor()) @ "ago. Reconnecting...";
}

static function string Text()
{
	local string S;

	if (HostLeft())
	{
		return HostLeftLine();
	}
	S = class'CoopDropWait'.static.Lines();
	Add(S, class'CoopHeartbeat'.static.Line());
	Add(S, ProgressLine());
	Add(S, AvengerWaitLine());
	Add(S, class'CoopDebrief'.static.StatusLine());
	Add(S, TacticalLine());
	if (default.bTransferSave)
	{
		Add(S, "Saving the game. The next map loads after the save.");
	}
	return S;
}

static function Add(out string S, string Line)
{
	if (Line != "")
	{
		S $= (S == "" ? "" : "<br/>") $ Line;
	}
}

static function string ProgressLine()
{
	local string P;

	P = Progress();
	if (P == "" || !class'CoopRoster'.static.GuestSide())
	{
		return "";
	}
	return "Receiving the host's campaign:" @ P;
}

// Host on the Avenger after a mission or a load from the pause menu: the guests of that mission or load come back before
// the campaign goes out (CoopLink.AwaitLoadGuests).
static function string AvengerWaitLine()
{
	local string Names;
	local int Slot;

	if (class'CoopRoster'.static.GuestSide() || class'CoopSession'.static.InTactical()
		|| !(class'CoopLink'.default.bCampaignWait || class'CoopLink'.default.bReopenAfterReturn))
	{
		return "";
	}
	foreach class'CoopLink'.default.MissionSlots(Slot)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
		{
			Names $= (Names == "" ? "" : ", ") $ class'CoopRoster'.static.DisplayName(Slot);
		}
	}
	if (Names == "")
	{
		return "";
	}
	if (!class'CoopLink'.default.bCampaignWait)
	{
		return "Waiting for" @ Names @ "to rejoin the Avenger.";
	}
	return "Waiting for" @ Names @ "to rejoin the Avenger. The game goes on without them in"
		@ class'CoopDropWait'.static.MinSec(int(class'CoopLink'.default.WaitUntil - class'CoopLink'.static.Now())) $ ".";
}

// The tactical ruleset's own waits.
static function string TacticalLine()
{
	local CoopTacticalRuleset Rules;
	local string Name;

	Rules = class'CoopSession'.static.InTactical() ? CoopTacticalRuleset(`TACTICALRULES) : none;
	if (Rules == none)
	{
		default.bInHandoff = false;
		return "";
	}
	if (Rules.IsInState('CoopGuestEndedMission'))
	{
		return "Your turn ended the mission. The host ends it for everyone.";
	}
	if (Rules.IsInState('CoopGuestTransferred'))
	{
		return "Your turn moved the mission on. The host loads the next map.";
	}
	if (!Rules.IsInState('TurnPhase_CoopHandoff'))
	{
		default.bInHandoff = false;
		return "";
	}
	if (!default.bInHandoff)
	{
		default.bInHandoff = true;
		default.HandoffSince = class'CoopMissionLoading'.static.ClockSeconds();
	}
	if (class'CoopDropWait'.static.Since(default.HandoffSince) < HANDOFF_SHOW_SECONDS)
	{
		return "";
	}
	Name = class'CoopRoster'.static.DisplayName(class'CoopTactical'.static.ControllerOfInitiative(
		`XCOMHISTORY.GetGameStateForObjectID(Rules.CachedUnitActionInitiativeRef.ObjectID)));
	return "Handing the turn to" @ Name $ "...";
}

// CoopWaitPanel.Refresh, when its box changes: one log line per new text (the times that count up in it do not count).
static function LogChange(string S)
{
	local string Shape;
	local int i;

	for (i = 0; i <= 9; i++)
	{
		Shape = Repl(i == 0 ? S : Shape, string(i), "#");
	}
	if (Shape != default.LastLogged)
	{
		default.LastLogged = Shape;
		`log("status line:" @ (S == "" ? "(none)" : Repl(S, "<br/>", " / ")),, 'CoopHUD');
	}
}
