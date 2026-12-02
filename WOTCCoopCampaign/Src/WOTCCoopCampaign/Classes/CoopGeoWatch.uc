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

// CoopSession.GrantBaton: a scan on this Geoscape stops, as the Scan button stops it, so the site's scan pauses in
// the history. The next holder's clock does not scan.
static function StopScan()
{
	if (`HQGAME == none || !GeoscapeOpen() || `GAME.GetGeoscape() == none || !`GAME.GetGeoscape().IsScanning()
		|| `HQPRES.StrategyMap2D == none)
	{
		return;
	}
	`log("geoscape: control leaves while scanning, scan stopped",, 'CoopGeo');
	`HQPRES.StrategyMap2D.ToggleScan();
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
			&& `GAME.GetGeoscape().m_fTimeScale == 0)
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
	local float NewTime;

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
