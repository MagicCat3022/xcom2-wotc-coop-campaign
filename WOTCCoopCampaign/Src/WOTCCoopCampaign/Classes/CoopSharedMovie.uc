//---------------------------------------------------------------------------------------
//  FILE:    CoopSharedMovie.uc
//  PURPOSE: A story movie plays on every machine at once (the user's Q118 and Q137; the native-seams spike, Q3). When
//           the narrative manager of one machine starts a story Bink (CoopNarrativeMgr), the host holds the start until
//           every player is ready, then every machine starts it at the same moment and plays it as the game does: with
//           UIPlayMovie's wait, so the game stops under it and the player's skip key ends it. A player still on its way
//           between maps cannot join later: a Bink starts at a key frame only, and most story movies have one key
//           frame, their first (spike run 20261207-195656-test_seams_moviestart-jcshz_tj).
//           - The trigger. The host's own movie starts a hold here (Request). A guest's movie goes to the host as
//             "CoopMovieAsk"; the host holds it the same way, and the guest's conversation waits for the start.
//           - The hold. Each CALL_SECONDS the host sends "CoopMovieCall"(index, stamp); each guest answers
//             "CoopMovieReady"(slot, index, stamp, why), why "" when it is ready (ReadyWhy: no trip of
//             CoopMissionLoading, its screens up, no movie playing). The stamp comes back with the answer and gives the
//             round trip. Once every live guest is ready, or after ReadySeconds with the ready ones, the host sends
//             "CoopMovieStart"(index, bink, audio event, flags, count, then the slot and the lead of each guest that
//             starts): a guest starts its lead after the command came, the host StartLeadMs after it sent it. A guest's
//             lead is the host's less half its round trip (GuestLeadMs), so every machine starts at one moment.
//           - The start. Each machine announces the movie as a heartbeat phase (CoopHeartbeat: its game stops while
//             the movie plays) and starts it in its first frame at or after its moment (CoopMovieTicker). The machine
//             whose narrative started it plays it through its narrative manager (CoopNarrativeMgr.PlaySharedMovie); every
//             other machine plays it by itself (PlayHere).
//           - The end. A skip ends only the skipper's copy. Each guest reports its end ("CoopMovieEnded"); the host
//             keeps who still watches and sends the list ("CoopMovieWatching"(index, slots)). A machine whose movie
//             ended while others still watch shows CoopMovieWaitScreen (black, and who still watches) until the list is
//             empty: the movie is over on every machine, and the conversation goes on (Over). A player that leaves, or
//             watches past the cutscene bound of CoopHeartbeat, stops counting.
//           A plain Object (delegates on the network manager must not point at Actors); the state lives in class
//           defaults, and a map's unload drops it (MapUnloads).
//---------------------------------------------------------------------------------------
class CoopSharedMovie extends Object config(CoopCampaign);

const JOB_NONE = 0;
const JOB_ASKED = 1;      // guest: asked the host for its movie, waits for the start
const JOB_HOLD = 2;       // host: waits until every player is ready
const JOB_DUE = 3;        // the start is set on this machine (StartAt)
const JOB_PLAYING = 4;    // this machine plays it: its game stops until the movie ends here
const JOB_WAITING = 5;    // over here, while other players still watch it

const FLAG_STOP_SOUND = 1;         // the movie's sound stops with it (the moment's DontStopAudioEventOnCompletion off)
const FLAG_CINEMATIC_SOUND = 2;    // the game's sound and music go quiet for it (bUseCinematicSoundClass)

const CALL_SECONDS = 1.0;
const MIN_LEAD_MS = 1000;     // the heartbeat's announcement leaves in it (ANNOUNCE_LEAD), and the start command arrives
const RECENT_SECONDS = 600;   // a conversation of a movie that every machine played this long ago or less ends without it
const MAX_RECENT = 8;
const DAY_MS = 86400000;
const WAIT_MARGIN_SECONDS = 10;    // guest: waits this long past the cutscene's bound for the host's word that the movie is over

var config int ReadySeconds;   // host: the longest a movie waits for a player that is not ready
var config int AskSeconds;     // guest: a movie the host has not started this long after the ask plays here alone

// runtime state (config only so the defaults may be written)
var config bool bInited;
var config int Job;                    // JOB_*
var config int Index;                  // the host's number of the movie
var config string Bink;
var config string AudioEvent;
var config int Flags;                  // FLAG_*
var config int FromSlot;               // the player whose narrative started it
var config bool bConversation;         // this machine's narrative manager waits for the movie's end on every machine
var config bool bOwnSound;             // PlayHere quieted the game's sound and music for it
var config float JobAt;                // RealTimeSeconds when the hold or the ask began
var config float CallAt;               // host: RealTimeSeconds of the last readiness call
var config float StartAt;              // RealTimeSeconds of this machine's start
var config int StartedWall;            // ms of the day of this machine's start
var config array<int> Watching;        // the players who still watch it (the host's list; a guest's copy of it)
var config array<int> ReadySlots;      // host: the players whose last answer said ready
var config array<int> ReadyRtt;        // host: the round trip of each of those answers, ms
var config array<int> WaitSlots;       // host: the players whose last answer said not ready
var config array<string> WaitWhy;      // host: why, as each of them said
var config string LastAnswer;          // guest: its last answer to a call, for the log
var config array<string> Recent;       // movies every machine played lately
var config array<int> RecentAt;        // clock seconds of each (CoopDropWait.Clock)
var config array<string> QueueBink;    // movies asked for while another one runs
var config array<string> QueueAudio;
var config array<int> QueueFlags;
var config array<int> QueueFrom;
var config array<int> QueueConversation;
var config int OverCount;              // movies over on this machine (the harness's @waitmovieover)
var config bool bTestNoUI;             // test hook: a script test has no presentation layer and no movie player (screens up, no movie)

static function Init()
{
	local CoopSharedMovie Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopSharedMovie';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

// ms of the day by the PC's clock: the game's own clock stops while a movie plays, and lab copies share one PC clock,
// so the lines of two copies compare.
static function int WallMs()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
}

static function int WallSince(int Wall)
{
	local int Ms;

	Ms = WallMs() - Wall;
	return Ms < 0 ? Ms + DAY_MS : Ms;
}

static function XComPresentationLayerBase PresOf()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return PC != none ? PC.Pres : none;
}

static function CoopNarrativeMgr Manager()
{
	local XComPresentationLayerBase Pres;

	Pres = PresOf();
	return Pres != none ? CoopNarrativeMgr(Pres.m_kNarrativeUIMgr) : none;
}

// A story movie of this machine goes to every player: a co-op campaign with partners (CoopHeartbeat.HasPartners). The
// host with no guest it hears starts it after the lead alone: a guest that connects meanwhile hears the movie's phase.
static function bool Shares()
{
	return class'CoopRole'.static.CoopActive() && class'CoopHeartbeat'.static.HasPartners();
}

// This machine plays the guest's part: connected to a host, or holding the slot its host gave it.
static function bool OnGuest()
{
	return class'CoopHeartbeat'.static.OnGuest();
}

// Host: the guests it hears now (CoopRole.LiveGuest).
static function array<int> LiveGuests()
{
	local array<int> Live;
	local int Slot;

	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (class'CoopRole'.static.LiveGuest(Slot))
		{
			Live.AddItem(Slot);
		}
	}
	return Live;
}

// The player's name, "(here)" after this machine's own
static function string Who(int Slot)
{
	return class'CoopRoster'.static.DisplayName(Slot) $ (Slot == class'CoopRole'.static.LocalSlot() ? " (here)" : "");
}

// ---------------------------------------------------------------- the rules (script tests)

// The host's lead from its send of the start to its own start: the start command and each machine's heartbeat
// announcement leave in it, also to the slowest guest.
static function int StartLeadMs(int MaxRttMs)
{
	return MIN_LEAD_MS + Max(MaxRttMs, 0);
}

// A guest's lead from the start command's arrival: the command took about half the round trip to come.
static function int GuestLeadMs(int LeadMs, int RttMs)
{
	return LeadMs - Max(RttMs, 0) / 2;
}

// Why a machine cannot start a movie now; "" when it can. A movie that starts on a map whose load is still under way
// dies with the next map change, and a late start cannot join a movie mid-way.
static function string ReadyText(bool bTrip, bool bLeaving, bool bMainMenu, bool bScreensUp, bool bMoviePlays, bool bOtherMovie)
{
	if (bTrip)
	{
		return "on its way between maps";
	}
	if (bLeaving)
	{
		return "leaving the map";
	}
	if (bMainMenu)
	{
		return "on the main menu";
	}
	if (!bScreensUp)
	{
		return "its screens are not up";
	}
	if (bOtherMovie)
	{
		return "another story movie is under way";
	}
	if (bMoviePlays)
	{
		return "a movie plays";
	}
	return "";
}

static function string ReadyWhy()
{
	local XComPresentationLayerBase Pres;
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	Pres = PresOf();
	return ReadyText(class'CoopMissionLoading'.default.bActive, class'CoopLink'.default.LeaveAt > 0, XComShell(WI.Game) != none,
		default.bTestNoUI || (Pres != none && Pres.IsPresentationLayerReady()),
		!default.bTestNoUI && class'XComEngine'.static.IsAnyMoviePlaying(), default.Job >= JOB_DUE);
}

// The players of Slots other than Me, as the wait screen names them: "Ann", "Ann and Bob", "Ann, Bob and Cleo".
static function string NameList(array<int> Slots, int Me)
{
	local array<string> Names;
	local string S;
	local int Slot, i;

	foreach Slots(Slot)
	{
		if (Slot != Me)
		{
			Names.AddItem(class'CoopRoster'.static.DisplayName(Slot));
		}
	}
	for (i = 0; i < Names.Length; i++)
	{
		if (i > 0)
		{
			S $= (i == Names.Length - 1) ? " and " : ", ";
		}
		S $= Names[i];
	}
	return S;
}

// The wait screen's line: who still watches, "" when nobody else does.
static function string WaitText(array<int> Slots, int Me)
{
	local string Names;
	local int Others, Slot;

	Names = NameList(Slots, Me);
	if (Names == "")
	{
		return "";
	}
	foreach Slots(Slot)
	{
		if (Slot != Me)
		{
			Others++;
		}
	}
	return Names @ (Others == 1 ? "is" : "are") @ "still watching the cutscene.";
}

static function string WaitLine()
{
	return WaitText(default.Watching, class'CoopRole'.static.LocalSlot());
}

static function string SlotList(array<int> Slots)
{
	local string S;
	local int Slot;

	foreach Slots(Slot)
	{
		S $= (S == "" ? "" : ",") $ Slot;
	}
	return S;
}

static function array<int> ParseSlots(string S)
{
	local array<string> Parts;
	local array<int> Slots;
	local string Part;

	ParseStringIntoArray(S, Parts, ",", true);
	foreach Parts(Part)
	{
		Slots.AddItem(int(Part));
	}
	return Slots;
}

// ---------------------------------------------------------------- the trigger

// This machine's narrative manager starts the story Bink InBink (CoopNarrativeMgr.BeginConversation): its conversation
// waits until the movie is over on every machine (CoopNarrativeMgr.EndShared).
static function Request(string InBink, string InAudio, int InFlags)
{
	if (default.Job != JOB_NONE && InBink ~= default.Bink)
	{
		default.bConversation = true;
		`log("shared movie" @ default.Index $ ":" @ InBink @ "is under way here: this machine's conversation waits for it",, 'CoopMovie');
		return;
	}
	if (Recently(InBink))
	{
		`log("shared movie:" @ InBink @ "played on every machine a moment ago: this machine's conversation ends without it",, 'CoopMovie');
		class'CoopNarrativeMgr'.static.EndShared();
		return;
	}
	if (default.Job != JOB_NONE)
	{
		Enqueue(InBink, InAudio, InFlags, class'CoopRole'.static.LocalSlot(), true);
		return;
	}
	Begin(InBink, InAudio, InFlags, class'CoopRole'.static.LocalSlot(), true);
}

// The host holds a movie; a guest asks the host for it.
static function Begin(string InBink, string InAudio, int InFlags, int From, bool bConv)
{
	local array<byte> Params;

	SetMovie(InBink, InAudio, InFlags, From, bConv);
	default.JobAt = Now();
	class'CoopMovieTicker'.static.Ensure();
	if (OnGuest())
	{
		default.Job = JOB_ASKED;
		default.Index = 0;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(InBink, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(InAudio, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(InFlags, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopMovieAsk", Params);
		`log("shared movie:" @ InBink @ "starts on this machine: asked the host to start it on every machine",, 'CoopMovie');
		return;
	}
	default.Index++;
	default.Job = JOB_HOLD;
	default.CallAt = -CALL_SECONDS;
	default.ReadySlots.Length = 0;
	default.ReadyRtt.Length = 0;
	default.WaitSlots.Length = 0;
	default.WaitWhy.Length = 0;
	`log("shared movie" @ default.Index $ ":" @ InBink @ "(" $ Who(From) $ "'s story): the host holds it until every player is ready",, 'CoopMovie');
}

static function SetMovie(string InBink, string InAudio, int InFlags, int From, bool bConv)
{
	default.Bink = InBink;
	default.AudioEvent = InAudio;
	default.Flags = InFlags;
	default.FromSlot = From;
	default.bConversation = bConv;
	default.Watching.Length = 0;
}

static function Enqueue(string InBink, string InAudio, int InFlags, int From, bool bConv)
{
	default.QueueBink.AddItem(InBink);
	default.QueueAudio.AddItem(InAudio);
	default.QueueFlags.AddItem(InFlags);
	default.QueueFrom.AddItem(From);
	default.QueueConversation.AddItem(bConv ? 1 : 0);
	`log("shared movie:" @ InBink @ "(" $ Who(From) $ "'s story) waits for the movie under way," @ default.Bink,, 'CoopMovie');
}

static function bool Recently(string InBink)
{
	local int i;

	i = default.Recent.Find(InBink);
	return i != INDEX_NONE && class'CoopDropWait'.static.Since(default.RecentAt[i]) <= RECENT_SECONDS;
}

static function Remember(string InBink)
{
	local int i;

	i = default.Recent.Find(InBink);
	if (i != INDEX_NONE)
	{
		default.Recent.Remove(i, 1);
		default.RecentAt.Remove(i, 1);
	}
	default.Recent.AddItem(InBink);
	default.RecentAt.AddItem(class'CoopDropWait'.static.Clock());
	if (default.Recent.Length > MAX_RECENT)
	{
		default.Recent.Remove(0, 1);
		default.RecentAt.Remove(0, 1);
	}
}

// ---------------------------------------------------------------- each frame (CoopMovieTicker)

static function Tick()
{
	switch (default.Job)
	{
	case JOB_HOLD:
		TickHold();
		break;
	case JOB_ASKED:
		if (!class'CoopRole'.static.IsGuest())
		{
			PlayAlone("the connection to the host closed");
		}
		else if (Now() - default.JobAt >= default.AskSeconds)
		{
			PlayAlone("the host did not start it in" @ default.AskSeconds @ "s");
		}
		break;
	case JOB_DUE:
		if (Now() >= default.StartAt)
		{
			Play();
		}
		break;
	case JOB_WAITING:
		TickWaiting();
		break;
	}
}

// Host: a readiness call each CALL_SECONDS; the start once every live guest is ready, or after ReadySeconds.
static function TickHold()
{
	local array<int> Live, Missing;
	local string Mine, Left;
	local int Slot, i;
	local bool bAll;

	Live = LiveGuests();
	for (i = default.ReadySlots.Length - 1; i >= 0; i--)
	{
		if (Live.Find(default.ReadySlots[i]) == INDEX_NONE)
		{
			default.ReadySlots.Remove(i, 1);
			default.ReadyRtt.Remove(i, 1);
		}
	}
	if (Live.Length > 0 && Now() - default.CallAt >= CALL_SECONDS)
	{
		default.CallAt = Now();
		SendCall();
	}
	foreach Live(Slot)
	{
		if (default.ReadySlots.Find(Slot) == INDEX_NONE)
		{
			Missing.AddItem(Slot);
		}
	}
	Mine = ReadyWhy();
	bAll = Missing.Length == 0 && Mine == "";
	if (!bAll && Now() - default.JobAt < default.ReadySeconds)
	{
		return;
	}
	// A history announced a moment ago goes out first: the movie stops this game, and the paced transfer with it. A
	// command sent with it can miss a guest that applies it (WroteAgo), and the apply blocks the guest: every guest
	// answers again after it.
	class'CoopTacticalNet'.static.SendAnnounced(true);
	if (class'CoopTacticalNet'.static.WroteAgo() < CALL_SECONDS)
	{
		if (default.ReadySlots.Length > 0)
		{
			`log("shared movie" @ default.Index $ ": a whole history went out: the players answer again after its apply",, 'CoopMovie');
			default.ReadySlots.Length = 0;
			default.ReadyRtt.Length = 0;
		}
		return;
	}
	if (bAll)
	{
		`log("shared movie" @ default.Index $ ": every player is ready after" @ int((Now() - default.JobAt) * 1000) @ "ms",, 'CoopMovie');
		Start();
		return;
	}
	foreach Missing(Slot)
	{
		i = default.WaitSlots.Find(Slot);
		Left $= (Left == "" ? "" : ", ") $ class'CoopRoster'.static.DisplayName(Slot) @ "(" $ (i != INDEX_NONE ? default.WaitWhy[i] : "no answer") $ ")";
	}
	`log("shared movie" @ default.Index $ ": starts without the players not ready after" @ default.ReadySeconds @ "s:" @ (Left == "" ? "none" : Left)
		$ (Mine == "" ? "" : "; this machine:" @ Mine),, 'CoopMovie');
	Start();
}

static function SendCall()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(int(Now() * 1000), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMovieCall", Params);
}

// Host: "CoopMovieStart" to the guests that are ready, and its own start StartLeadMs later.
static function Start()
{
	local array<byte> Params;
	local int MaxRtt, Lead, i;
	local string Leads;

	for (i = 0; i < default.ReadyRtt.Length; i++)
	{
		MaxRtt = Max(MaxRtt, default.ReadyRtt[i]);
	}
	Lead = StartLeadMs(MaxRtt);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(default.Bink, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(default.AudioEvent, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Flags, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.ReadySlots.Length, Params);
	default.Watching.Length = 0;
	default.Watching.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	for (i = 0; i < default.ReadySlots.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.ReadySlots[i], Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(GuestLeadMs(Lead, default.ReadyRtt[i]), Params);
		default.Watching.AddItem(default.ReadySlots[i]);
		Leads $= (Leads == "" ? "" : ", ") $ "player" @ default.ReadySlots[i] @ GuestLeadMs(Lead, default.ReadyRtt[i]) @ "ms after the command (round trip"
			@ default.ReadyRtt[i] @ "ms)";
	}
	if (default.ReadySlots.Length > 0)
	{
		`XCOMNETMANAGER.SendRemoteCommand("CoopMovieStart", Params);
	}
	`log("shared movie" @ default.Index $ ":" @ default.Bink @ "starts on every machine at one moment: here in" @ Lead @ "ms"
		$ (Leads == "" ? "" : ";" @ Leads),, 'CoopMovie');
	Due(Lead);
}

// This machine starts it LeadMs from now. Its game stops while the movie plays: the partners hear it first.
static function Due(int LeadMs)
{
	default.Job = JOB_DUE;
	default.StartAt = Now() + float(LeadMs) / 1000.0;
	class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopActivity'.static.Tick();    // the player list names the movie before the game stops
	class'CoopMovieTicker'.static.Ensure();
}

// Guest: the host did not start the movie this machine asked for; it plays here only.
static function PlayAlone(string Why)
{
	`log("shared movie:" @ default.Bink @ "plays on this machine alone:" @ Why,, 'CoopMovie');
	default.Watching.Length = 0;
	default.Watching.AddItem(class'CoopRole'.static.LocalSlot());
	Due(MIN_LEAD_MS);
}

// The moment has come: the game stops until the movie ends here, by its end or by the player's skip.
static function Play()
{
	local CoopNarrativeMgr Mgr;

	default.Job = JOB_PLAYING;
	default.StartedWall = WallMs();
	if (class'CoopHeartbeat'.default.MyPhase != class'CoopHeartbeat'.const.PHASE_CUTSCENE)
	{
		// a history send announced during the lead replaced the movie's phase
		class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	}
	`log("shared movie" @ default.Index $ ":" @ default.Bink @ "starts now, wall=" $ default.StartedWall @ "ms of the day,"
		@ int((Now() - default.StartAt) * 1000) @ "ms after its moment",, 'CoopMovie');
	Mgr = Manager();
	if (!default.bConversation || Mgr == none || !Mgr.PlaySharedMovie())
	{
		if (default.bConversation)
		{
			`log("shared movie" @ default.Index $ ": this machine's conversation of it is gone: the movie plays without it",, 'CoopMovie');
		}
		PlayHere();
	}
	LocalEnd();
}

// A machine whose narrative did not start the movie plays it as the game plays a story Bink: with the wait, its sound,
// and the game's sound and music quiet when the moment asks for it (back at Over).
static function PlayHere()
{
	local XComPresentationLayerBase Pres;
	local int SoundID;

	Pres = PresOf();
	if (Pres == none)
	{
		return;
	}
	if ((default.Flags & FLAG_CINEMATIC_SOUND) != 0 && Pres.m_kNarrativeUIMgr != none)
	{
		Pres.m_kNarrativeUIMgr.StartCinematicSound();
		default.bOwnSound = true;
	}
	SoundID = Pres.UIPlayMovie(default.Bink, true, false, default.AudioEvent);
	if ((default.Flags & FLAG_STOP_SOUND) != 0)
	{
		class'WorldInfo'.static.GetWorldInfo().StopAkSound(SoundID);
	}
}

// The movie ended on this machine: its end or the player's skip.
static function LocalEnd()
{
	local int Me, Played, i;

	Me = class'CoopRole'.static.LocalSlot();
	Played = WallSince(default.StartedWall);
	i = default.Watching.Find(Me);
	if (i != INDEX_NONE)
	{
		default.Watching.Remove(i, 1);
	}
	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	`log("shared movie" @ default.Index $ ":" @ default.Bink @ "ended here after" @ Played @ "ms, wall=" $ WallMs() $ ";"
		@ (default.Watching.Length > 0 ? "still watching:" @ NameList(default.Watching, Me) : "nobody else watches"),, 'CoopMovie');
	if (OnGuest())
	{
		SendEnded(Me, Played);
	}
	else
	{
		SendWatching();
	}
	if (default.Watching.Length > 0 && class'CoopSession'.static.IsConnected())
	{
		default.Job = JOB_WAITING;
		ShowWait();
		return;
	}
	Over((OnGuest() && !class'CoopSession'.static.IsConnected()) ? "no connection to the host" : "it ended here last");
}

static function SendEnded(int Slot, int Played)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Played, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMovieEnded", Params);
}

// Host: who still watches, to the guests; an empty list ends the movie on every machine.
static function SendWatching()
{
	local array<byte> Params;

	if (default.Index == 0 || class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(SlotList(default.Watching), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMovieWatching", Params);
}

// Over here, others still watching. A guest stops waiting when its host left, or when the host has not said the movie
// is over WAIT_MARGIN_SECONDS after the cutscene's bound; the host stops counting a guest that left or watches past
// that bound.
static function TickWaiting()
{
	local int i, Slot;
	local bool bChanged;

	if (OnGuest())
	{
		if (!class'CoopRole'.static.IsGuest())
		{
			Over("the connection to the host closed");
		}
		else if (WallSince(default.StartedWall) > (class'CoopHeartbeat'.default.CutsceneSeconds + WAIT_MARGIN_SECONDS) * 1000)
		{
			Over("the host did not say it is over" @ (class'CoopHeartbeat'.default.CutsceneSeconds + WAIT_MARGIN_SECONDS) @ "s after its start");
		}
		return;
	}
	for (i = default.Watching.Length - 1; i >= 0; i--)
	{
		Slot = default.Watching[i];
		if (!class'CoopRole'.static.LiveGuest(Slot))
		{
			`log("shared movie" @ default.Index $ ":" @ class'CoopRoster'.static.DisplayName(Slot) @ "left while watching it",, 'CoopMovie');
			default.Watching.Remove(i, 1);
			bChanged = true;
		}
		else if (WallSince(default.StartedWall) > class'CoopHeartbeat'.default.CutsceneSeconds * 1000)
		{
			`log("shared movie" @ default.Index $ ":" @ class'CoopRoster'.static.DisplayName(Slot) @ "still watches it after"
				@ class'CoopHeartbeat'.default.CutsceneSeconds @ "s: the game goes on without waiting for it",, 'CoopMovie');
			default.Watching.Remove(i, 1);
			bChanged = true;
		}
	}
	if (bChanged)
	{
		SendWatching();
	}
	if (default.Watching.Length == 0)
	{
		Over("every player has seen it");
	}
}

// The movie is over on every machine: the wait screen goes, and this machine's conversation goes on.
static function Over(string Why)
{
	local XComPresentationLayerBase Pres;
	local bool bConv;

	`log("shared movie" @ default.Index $ ":" @ default.Bink @ "is over on every machine (" $ Why $ "), wall=" $ WallMs() $ ": the game goes on",, 'CoopMovie');
	HideWait();
	Remember(default.Bink);
	bConv = default.bConversation;
	Pres = PresOf();
	if (default.bOwnSound && Pres != none && Pres.m_kNarrativeUIMgr != none)
	{
		Pres.m_kNarrativeUIMgr.StopCinematicSound();
	}
	Clear();
	default.OverCount++;
	if (bConv)
	{
		class'CoopNarrativeMgr'.static.EndShared();
	}
	Next();
}

static function Clear()
{
	default.Job = JOB_NONE;
	default.bConversation = false;
	default.bOwnSound = false;
	default.Watching.Length = 0;
}

// The movie asked for while another one ran.
static function Next()
{
	local string InBink, InAudio;
	local int InFlags, From;
	local bool bConv;

	if (default.QueueBink.Length == 0 || default.Job != JOB_NONE)
	{
		return;
	}
	InBink = default.QueueBink[0];
	InAudio = default.QueueAudio[0];
	InFlags = default.QueueFlags[0];
	From = default.QueueFrom[0];
	bConv = default.QueueConversation[0] != 0;
	default.QueueBink.Remove(0, 1);
	default.QueueAudio.Remove(0, 1);
	default.QueueFlags.Remove(0, 1);
	default.QueueFrom.Remove(0, 1);
	default.QueueConversation.Remove(0, 1);
	Begin(InBink, InAudio, InFlags, From, bConv);
}

static function ShowWait()
{
	local XComPresentationLayerBase Pres;

	Pres = PresOf();
	if (Pres == none || Pres.ScreenStack == none || Pres.ScreenStack.GetFirstInstanceOf(class'CoopMovieWaitScreen') != none)
	{
		return;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopMovieWaitScreen', Pres));
	`log("shared movie" @ default.Index $ ": the wait screen shows:" @ WaitLine(),, 'CoopMovie');
}

static function HideWait()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Screen;

	Pres = PresOf();
	if (Pres == none || Pres.ScreenStack == none)
	{
		return;
	}
	Screen = Pres.ScreenStack.GetFirstInstanceOf(class'CoopMovieWaitScreen');
	if (Screen != none)
	{
		Pres.ScreenStack.Pop(Screen);
	}
}

// A map unloads: a movie still held, asked for or waited on belongs to it (its conversation goes with it).
static function MapUnloads()
{
	if (default.Job != JOB_NONE)
	{
		`log("shared movie" @ default.Index $ ":" @ default.Bink @ "dropped: its map unloads",, 'CoopMovie');
	}
	Clear();
	Forget();
}

static function Forget()
{
	default.QueueBink.Length = 0;
	default.QueueAudio.Length = 0;
	default.QueueFlags.Length = 0;
	default.QueueFrom.Length = 0;
	default.QueueConversation.Length = 0;
}

// ---------------------------------------------------------------- the commands

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	switch (Command)
	{
	case "CoopMovieAsk":
		OnAsk(RawParams);
		break;
	case "CoopMovieCall":
		OnCall(RawParams);
		break;
	case "CoopMovieReady":
		OnReady(RawParams);
		break;
	case "CoopMovieStart":
		OnStart(RawParams);
		break;
	case "CoopMovieEnded":
		OnEnded(RawParams);
		break;
	case "CoopMovieWatching":
		OnWatching(RawParams);
		break;
	}
}

// Host: a guest's narrative starts a story movie.
function OnAsk(array<byte> RawParams)
{
	local int Slot, InFlags;
	local string InBink, InAudio;

	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	InBink = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	InAudio = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	InFlags = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (class'CoopRole'.static.IsGuest() || !class'CoopRole'.static.LiveGuest(Slot))
	{
		return;
	}
	`log("shared movie:" @ class'CoopRoster'.static.DisplayName(Slot) @ "asks to start" @ InBink @ "on every machine",, 'CoopMovie');
	if (default.Job != JOB_NONE && InBink ~= default.Bink)
	{
		return;    // under way already: the start reaches that guest too
	}
	if (default.Job != JOB_NONE)
	{
		Enqueue(InBink, InAudio, InFlags, Slot, false);
		return;
	}
	Begin(InBink, InAudio, InFlags, Slot, false);
}

// Guest: the host's readiness call; the answer carries the host's stamp back.
function OnCall(array<byte> RawParams)
{
	local array<byte> Params;
	local int CallIndex, Stamp;
	local string Why;

	CallIndex = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Stamp = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopRole'.static.IsGuest())
	{
		return;
	}
	Why = ReadyWhy();
	if ((Why == "" ? "ready" : Why) != default.LastAnswer)
	{
		default.LastAnswer = Why == "" ? "ready" : Why;
		`log("shared movie" @ CallIndex $ ": told the host:" @ (Why == "" ? "ready" : "not ready," @ Why),, 'CoopMovie');
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(CallIndex, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Stamp, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Why, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMovieReady", Params);
}

// Host: a guest's answer to the readiness call.
function OnReady(array<byte> RawParams)
{
	local int Slot, CallIndex, Stamp, Rtt, i;
	local string Why;

	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	CallIndex = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Stamp = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Why = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	if (class'CoopRole'.static.IsGuest() || default.Job != JOB_HOLD || CallIndex != default.Index || !class'CoopRole'.static.LiveGuest(Slot))
	{
		return;
	}
	Rtt = Max(int(Now() * 1000) - Stamp, 0);
	i = default.ReadySlots.Find(Slot);
	if (Why == "")
	{
		if (i == INDEX_NONE)
		{
			default.ReadySlots.AddItem(Slot);
			default.ReadyRtt.AddItem(Rtt);
			`log("shared movie" @ default.Index $ ":" @ class'CoopRoster'.static.DisplayName(Slot) @ "is ready, round trip" @ Rtt @ "ms",, 'CoopMovie');
		}
		else
		{
			default.ReadyRtt[i] = Rtt;
		}
		return;
	}
	if (i != INDEX_NONE)
	{
		default.ReadySlots.Remove(i, 1);
		default.ReadyRtt.Remove(i, 1);
	}
	i = default.WaitSlots.Find(Slot);
	if (i == INDEX_NONE)
	{
		default.WaitSlots.AddItem(Slot);
		default.WaitWhy.AddItem("");
		i = default.WaitSlots.Length - 1;
	}
	if (default.WaitWhy[i] != Why)
	{
		default.WaitWhy[i] = Why;
		`log("shared movie" @ default.Index $ ":" @ class'CoopRoster'.static.DisplayName(Slot) @ "is not ready:" @ Why,, 'CoopMovie');
	}
}

// Guest: the host's start, with this machine's lead when it is one of the players that start.
function OnStart(array<byte> RawParams)
{
	local array<int> Slots;
	local int StartIndex, InFlags, Count, Slot, Lead, MyLead, i, Me;
	local string InBink, InAudio;
	local bool bConv;

	StartIndex = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	InBink = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	InAudio = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	InFlags = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Me = class'CoopRole'.static.LocalSlot();
	MyLead = -1;
	Slots.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	for (i = 0; i < Count; i++)
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Lead = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Slots.AddItem(Slot);
		if (Slot == Me)
		{
			MyLead = Lead;
		}
	}
	if (!class'CoopRole'.static.IsGuest())
	{
		return;
	}
	default.LastAnswer = "";
	if (MyLead < 0)
	{
		`log("shared movie" @ StartIndex $ ":" @ InBink @ "starts on the other machines without this one",, 'CoopMovie');
		return;
	}
	bConv = default.Job == JOB_ASKED && InBink ~= default.Bink;
	if (default.Job == JOB_ASKED && !bConv)
	{
		Enqueue(default.Bink, default.AudioEvent, default.Flags, default.FromSlot, true);
	}
	else if (default.Job >= JOB_DUE)
	{
		`log("shared movie" @ StartIndex $ ":" @ InBink @ "came while movie" @ default.Index @ "is under way here: it starts on the other machines only",, 'CoopMovie');
		return;
	}
	SetMovie(InBink, InAudio, InFlags, class'XComGameState_CoopCampaign'.const.SLOT_HOST, bConv);
	default.Index = StartIndex;
	default.Watching = Slots;
	`log("shared movie" @ StartIndex $ ":" @ InBink @ "starts here in" @ MyLead @ "ms, on every machine at one moment",, 'CoopMovie');
	Due(MyLead);
}

// Host: a guest's movie ended (its end or its skip).
function OnEnded(array<byte> RawParams)
{
	local int Slot, EndIndex, Played, i;

	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	EndIndex = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Played = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (class'CoopRole'.static.IsGuest() || EndIndex != default.Index || default.Job < JOB_DUE)
	{
		return;
	}
	i = default.Watching.Find(Slot);
	if (i == INDEX_NONE)
	{
		return;
	}
	default.Watching.Remove(i, 1);
	`log("shared movie" @ default.Index $ ":" @ class'CoopRoster'.static.DisplayName(Slot) @ "ended it after" @ Played @ "ms; still watching:"
		@ (default.Watching.Length == 0 ? "nobody" : NameList(default.Watching, -1)),, 'CoopMovie');
	SendWatching();
	if (default.Job == JOB_WAITING && default.Watching.Length == 0)
	{
		Over("every player has seen it");
	}
}

// Guest: who still watches, from the host; empty: the movie is over on every machine.
function OnWatching(array<byte> RawParams)
{
	local int WatchIndex;
	local string List;
	local array<int> Slots;
	local int i;

	WatchIndex = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	List = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	if (!class'CoopRole'.static.IsGuest() || WatchIndex != default.Index || default.Job < JOB_DUE)
	{
		return;
	}
	Slots = ParseSlots(List);
	if (default.Job != JOB_WAITING)
	{
		default.Watching = Slots;
		return;
	}
	i = Slots.Find(class'CoopRole'.static.LocalSlot());
	if (i != INDEX_NONE)
	{
		Slots.Remove(i, 1);    // its own end is on its way to the host
	}
	default.Watching = Slots;
	if (Slots.Length == 0)
	{
		Over("every player has seen it");
	}
}

defaultproperties
{
}
