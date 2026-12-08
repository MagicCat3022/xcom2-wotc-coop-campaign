//---------------------------------------------------------------------------------------
//  FILE:    CoopGeoWatch.uc
//  PURPOSE: Everyone may open the Geoscape; only the player holding control (the baton) runs its clock, the others
//           watch time pass on the same Geoscape.
//           The holder, while its Geoscape is open, sends its clock every second ("CoopGeoTime": time of day, day,
//           month, year, time scale). A watcher keeps its own Geoscape paused (time scale 0, so it advances nothing
//           and writes no game state: XGGeoscape.Tick then only refreshes the visuals) and sets its clock and the
//           Earth's day/night to the holder's (WatchTime): the history's clock, or the holder's last clock when that
//           is fresh and later. What changes on the map (missions, scans finished) reaches it with the holder's merges
//           as before.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopGeoWatch extends Object config(CoopCampaign);

var config bool bInited;
var config bool bHaveHostTime;
var config float HostTime;
var config int HostDay, HostMonth, HostYear;
var config float HostScale;
var config int HostAt;          // clock seconds of the last host time (CoopMissionLoading.ClockSeconds)
var config bool bWatching;      // for the log: this guest is watching
var config bool bHolderFlying;  // HostTick: the Avenger flew at the last tick on the holder
var config bool bScanPaused;    // the holder's prompt paused this Geoscape's scan (NoteScanPause)

const FRESH_SECONDS = 2;        // a holder's clock is fresh this long after it arrives: the holder sends one each second

static function Init()
{
	local CoopGeoWatch Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopGeoWatch';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

static function bool GeoscapeOpen()
{
	return `HQPRES != none && `HQPRES.ScreenStack != none && `HQPRES.ScreenStack.GetFirstInstanceOf(class'UIStrategyMap') != none;
}

// Not holding the baton, on the Geoscape: this player watches the holder's clock.
static function bool Watching()
{
	return class'CoopSession'.static.IsConnected() && !class'CoopSession'.default.bHasBaton && `HQGAME != none && GeoscapeOpen();
}

// CoopHeadquartersGame.Tick, every frame before the Geoscape's own tick (the game spawns the Geoscape after itself):
// a watcher's clock stays at time scale 0 (XGGeoscape.PAUSED: no local time, no game state; the visuals still
// refresh), whatever set it in between. A scan started here and held for the baton sets TWELVE_HOURS after its
// frame is refused (UIStrategyMap.ToggleScan).
static function HoldClock()
{
	if (Watching() && `GAME.GetGeoscape() != none)
	{
		`GAME.GetGeoscape().m_fTimeScale = 0;
	}
}

// True while this Geoscape scans: its clock runs at the scan's speed.
static function bool Scanning()
{
	return `HQGAME != none && GeoscapeOpen() && `GAME.GetGeoscape() != none && `GAME.GetGeoscape().IsScanning();
}

// CoopSession.GrantBaton and HostTookBaton: a scan on this Geoscape stops, as the Scan button stops it, so the site's scan
// pauses in the history. The next holder's clock does not scan. A scan the prompt paused (NoteScanPause) stays stopped.
// True when a scan stopped.
static function bool StopScan()
{
	local bool bPaused;

	bPaused = default.bScanPaused;
	default.bScanPaused = false;
	if (Scanning() && `HQPRES.StrategyMap2D != none)
	{
		`HQPRES.StrategyMap2D.ToggleScan();
	}
	else if (!bPaused)
	{
		return false;
	}
	`log("geoscape: control leaves while scanning, scan stopped",, 'CoopGeo');
	return true;
}

// CoopBatonPrompt, before its dialog comes up: the dialog takes the focus from the Geoscape, and
// XComStrategyMap.OnLoseFocus pauses the clock and a scan with it (XGGeoscape.Pause), as under every screen over the
// Geoscape. Notes whether a scan pauses.
static function NoteScanPause()
{
	default.bScanPaused = Scanning();
}

// CoopBatonPrompt, after its dialog is gone: the holder keeps control, so the scan the dialog paused goes on, as the
// Scan button starts it again. The note is forgotten also when control went in between.
static function ResumeScan()
{
	if (!default.bScanPaused)
	{
		return;
	}
	default.bScanPaused = false;
	if (class'CoopSession'.default.bHasBaton && `HQGAME != none && GeoscapeOpen() && `HQPRES.StrategyMap2D != none
		&& !`GAME.GetGeoscape().IsScanning())
	{
		`log("geoscape: the scan the prompt paused goes on",, 'CoopGeo');
		`HQPRES.StrategyMap2D.ToggleScan(true);
	}
}

// The scan here stopped because control goes to player ToSlot, whose request was of Kind (CoopSession.REQUEST_ASK...)
// for SoldierID and Work: a toast here says why, and "CoopScanStopped" (giver, receiver, kind, soldier, work) gives the
// receiver its toast. The host passes a guest's on to another guest.
static function ScanStopped(int ToSlot, int Kind, int SoldierID, int Work)
{
	local array<byte> Params;

	class'CoopRoster'.static.Toast(ScanText(true, ToSlot, Kind, SoldierID, Work));
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ToSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(SoldierID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Work, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopScanStopped", Params);
}

// The toast of the player whose scan stopped (bGiver) or of the player who gets control; Other: the other player.
static function string ScanText(bool bGiver, int Other, int Kind, int SoldierID, int Work)
{
	local string S;

	if (bGiver)
	{
		S = "Your scan stopped:" @ class'CoopRoster'.static.DisplayName(Other)
			@ (Kind == class'CoopSession'.const.REQUEST_TAKE ? "took command" : "has command");
	}
	else
	{
		S = class'CoopRoster'.static.DisplayName(Other) $ "'s scan stopped:"
			@ (Kind == class'CoopSession'.const.REQUEST_TAKE ? "you took command" : "you have command");
	}
	if (Kind == class'CoopSession'.const.REQUEST_SOLDIER)
	{
		S @= "for" @ class'CoopActivity'.static.SoldierWork(SoldierID, Work);
	}
	return S;
}

// While the host picks the squad the Geoscape's clock stays paused for everyone: on the host Squad Select is open, and a
// guest sees the squad (CoopSquadView). Control lent for a soldier in the squad (CoopSquadLend) does not run it.
static function bool SquadPicked()
{
	if (class'CoopRole'.static.IsHost())
	{
		return `HQPRES != none && `HQPRES.ScreenStack != none && `HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none;
	}
	return class'CoopSquadView'.static.Current() != "";
}

// CoopLink.Tick, every second: the holder of the baton on its Geoscape sends its clock.
static function HostTick()
{
	local XGGeoscape Geo;
	local array<byte> Params;
	local bool bFlying;

	if (!class'CoopSession'.default.bHasBaton || !class'CoopSession'.static.IsConnected() || `HQGAME == none || !GeoscapeOpen())
	{
		return;
	}
	Init();
	// the partner's request that waited for the flight (CoopEditGate.AvengerFlying)
	bFlying = class'CoopEditGate'.static.AvengerFlying();
	if (default.bHolderFlying && !bFlying)
	{
		class'CoopEditGate'.static.ReleaseDeferred("the Avenger landed");
	}
	default.bHolderFlying = bFlying;
	Geo = `GAME.GetGeoscape();
	if (Geo == none)
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(string(Geo.m_kDateTime.m_fTime), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Geo.m_kDateTime.m_iDay, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Geo.m_kDateTime.m_iMonth, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Geo.m_kDateTime.m_iYear, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(string(Geo.m_fTimeScale), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopGeoTime", Params);
}

// CoopHUDScreen, ten times a second on the Avenger: whoever does not hold the baton watches.
static function GuestTick()
{
	local XGGeoscape Geo;
	local XComGameState_GameTime TimeState;
	local bool bWatch;

	Init();
	bWatch = Watching();
	if (bWatch != default.bWatching)
	{
		default.bWatching = bWatch;
		`log("geoscape:" @ (bWatch ? "watching the Geoscape of the player in control" : "not watching"),, 'CoopGeo');
		if (!bWatch && class'CoopSession'.default.bHasBaton && `HQGAME != none && GeoscapeOpen() && `GAME.GetGeoscape() != none
			&& `GAME.GetGeoscape().m_fTimeScale == 0 && !SquadPicked())
		{
			`GAME.GetGeoscape().Resume();    // control arrived while watching: our clock runs again
		}
	}
	if (!bWatch)
	{
		class'CoopEditGate'.static.RunGeoAction();
		return;
	}
	Geo = `GAME.GetGeoscape();
	TimeState = XComGameState_GameTime(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_GameTime', true));
	if (Geo == none || TimeState == none)
	{
		return;
	}
	HoldClock();
	Geo.m_kDateTime = WatchTime(Geo.m_kDateTime, TimeState.CurrentTime);
	`STRATEGYRULES.GameTime = Geo.m_kDateTime;
	if (`EARTH != none)
	{
		`EARTH.SetTime(Geo.m_kDateTime);
	}
}

// The clock a watcher shows (GuestTick). History is the clock in the history: the holder writes it as its Geoscape
// pauses and as it gives control away (CoopSession.CommitClock). Between its pauses the holder's clock runs ahead of
// the history, and only "CoopGeoTime" carries it: the holder's last clock counts while it is fresh and later. Once
// the holder's Geoscape closes or control moves, no clock comes, and the last one goes stale. Shown is the clock this
// watcher shows: the result is never earlier.
static function TDateTime WatchTime(TDateTime Shown, TDateTime History)
{
	local TDateTime Time, Sent;

	Time = History;
	if (default.bHaveHostTime && class'CoopResync'.static.SecondsSince(default.HostAt) <= FRESH_SECONDS)
	{
		Sent.m_fTime = default.HostTime;
		Sent.m_iDay = default.HostDay;
		Sent.m_iMonth = default.HostMonth;
		Sent.m_iYear = default.HostYear;
		if (Earlier(Time, Sent))
		{
			Time = Sent;
		}
	}
	if (Earlier(Time, Shown))
	{
		Time = Shown;
	}
	return Time;
}

// True when A is before B, to the fraction of a second (X2StrategyGameRulesetDataStructures.LessThan stops at the
// second).
static function bool Earlier(TDateTime A, TDateTime B)
{
	if (A.m_iYear != B.m_iYear)
	{
		return A.m_iYear < B.m_iYear;
	}
	if (A.m_iMonth != B.m_iMonth)
	{
		return A.m_iMonth < B.m_iMonth;
	}
	if (A.m_iDay != B.m_iDay)
	{
		return A.m_iDay < B.m_iDay;
	}
	return A.m_fTime < B.m_fTime;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local array<byte> Received;
	local float NewTime;
	local int Giver, Receiver, Kind, SoldierID, Work;

	if (Command == "CoopScanStopped")
	{
		Received = RawParams;
		Giver = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Receiver = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		SoldierID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Work = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsHost() && !class'CoopRole'.static.LiveGuest(Giver))
		{
			`log("geoscape: the scan notice of player" @ Giver @ "ignored: its connection is not live",, 'CoopGeo');
			return;
		}
		if (Receiver == class'CoopRoster'.static.MySlot())
		{
			`log("geoscape: player" @ Giver $ "'s scan stopped as control comes here",, 'CoopGeo');
			class'CoopRoster'.static.Toast(ScanText(false, Giver, Kind, SoldierID, Work));
		}
		else if (class'CoopRole'.static.IsHost())
		{
			`XCOMNETMANAGER.SendRemoteCommand(Command, Received);    // a guest's scan, control to another guest
		}
		return;
	}
	if (Command != "CoopGeoTime")
	{
		return;
	}
	NewTime = float(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
	default.HostDay = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.HostMonth = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.HostYear = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.HostScale = float(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
	if (!default.bHaveHostTime)
	{
		`log("geoscape: host clock received" @ default.HostYear $ "-" $ default.HostMonth $ "-" $ default.HostDay @ int(NewTime) @ "scale" @ default.HostScale,, 'CoopGeo');
	}
	default.HostTime = NewTime;
	default.bHaveHostTime = true;
	default.HostAt = class'CoopMissionLoading'.static.ClockSeconds();
}
