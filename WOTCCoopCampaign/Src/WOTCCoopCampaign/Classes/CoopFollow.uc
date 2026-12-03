//---------------------------------------------------------------------------------------
//  FILE:    CoopFollow.uc
//  PURPOSE: Follow mode on the Avenger: a player without control opens the screens the player with control has
//           open, read-only, and sees each selection as it changes. One FollowEntry describes one mirrored screen;
//           CoopFollowScreens reads, opens, selects, redraws and closes screens by entry.
//           The holder (control, connected, on the Avenger) reads its screen stack every SAMPLE_SECONDS (ReadStack)
//           and sends "CoopFollow"(slot, want, room, unmirrored text, entries) when it changes and every RESEND_SECONDS;
//           the host passes a guest's message on to the other guests. want is the holder's batch frame that carries
//           its changes so far (Want): the follower opens, selects and closes screens only once that batch has merged
//           here (CoopSession.AppliedBatch), so a screen never shows a state this copy does not have yet.
//           The follower (Start, Stop) brings the screens it opened (Shown) in step with the latest chain (Plan,
//           NextChange), redraws them after each merge (Merged), keeps every screen of its stack from taking input
//           (Lock) except the chat's text input, and turns the camera to the holder's room when no mirrored room
//           screen does (CameraTick).
//           Screens pushed while the follower opens or selects are mirrored (IsMirrored): CoopEditGate does not
//           count them as edits. CoopFollowBar's timer drives both sides.
//           A plain Object; the state lives in class defaults (they survive map changes).
//---------------------------------------------------------------------------------------
class CoopFollow extends Object config(CoopCampaign);

// One screen of the holder's stack, as the follower opens it.
struct FollowEntry
{
	var name ScreenClass;        // the exact class of the holder's screen
	var int ObjectID;            // what the screen is about: soldier, facility, room, weapon (0: none)
	var int SelectedID;          // the selected object: tech, project, unit, item, recruit (0: none)
	var name SelectedTemplate;   // the selected template: item, facility, upgrade, ability ('': none)
	var int Tab;                 // a tab, list or slot index (-1: none)
	var int Extra;               // a second index: promotion column, slot row (-1: none)
};

const SAMPLE_SECONDS = 0.25;
const RESEND_SECONDS = 2.0;
const FRESH_SECONDS = 6;     // the holder's messages arrive while the newest is at most this old (it resends every 2 s)
const MAX_STEPS = 32;        // closes and selects one follower tick runs at most

var config bool bInited;

// Holder: the last sample and the message as last sent.
var config float SampledAt;      // CoopFollowBar's WorldInfo.RealTimeSeconds
var config float SentAt;
var config string SentKey;
var config string SentChain;
var config int SentWant;
var config string SentUnmirrored;

// Every player: the latest message from another player.
var config bool bHasLatest;
var config int LatestSlot;
var config int LatestWant;
var config int LatestRoom;
var config string LatestUnmirrored;
var config array<FollowEntry> LatestChain;
var config int LatestAt;         // CoopMissionLoading.ClockSeconds()

// Follower.
var config bool bFollowing;
var config int FollowSlot;
var config array<FollowEntry> Shown;      // the entries of the screens this follower opened, bottom up
var config array<name> ShownNames;        // the Screen.Name of each
var config array<name> MirroredNames;     // every screen pushed while an Open or Select ran
var config bool bOpening;                 // an Open or Select runs
var config int FailedAt;                  // the entry of FailedChain that could not open
var config string FailedChain;
var config int WaitLogged;                // the want of the batch wait last logged (-1: none)
var config bool bShownLogged;
var config array<int> Changed;            // the objects of the merges since the last redraw
var config int CameraRoom;                // the room the camera turned to (-1: the whole Avenger)
var config int DroppedFrames;             // frames CoopStrategyRuleset dropped while a family opened or redrew a screen
var config bool bNarrativesWerePaused;    // the narrative manager's bPaused before following started

// Follower: the input lock, with the values it replaced.
var config array<name> LockNames;
var config array<int> LockFlags;          // bit 0: bIsFocused, bit 1: bProcessMouseEventsIfNotFocused
var config bool bGateSaved;
var config bool bGateWas;

// An entry for ScreenClass with nothing selected.
static function FollowEntry NewEntry(name ScreenClass)
{
	local FollowEntry Entry;

	Entry.ScreenClass = ScreenClass;
	Entry.Tab = -1;
	Entry.Extra = -1;
	return Entry;
}

// The entry as the holder's "follow: sent" and the follower's "follow: shown" lines write it.
static function string EntryString(const out FollowEntry Entry)
{
	return Entry.ScreenClass $ "{obj=" $ Entry.ObjectID $ ",sel=" $ Entry.SelectedID $ ",tpl=" $ Entry.SelectedTemplate
		$ ",tab=" $ Entry.Tab $ ",x=" $ Entry.Extra $ "}";
}

// The entries bottom up, joined by " > "; "base" for none.
static function string ChainString(const out array<FollowEntry> Chain)
{
	local FollowEntry Entry;
	local string Text;
	local int i;

	if (Chain.Length == 0)
	{
		return "base";
	}
	for (i = 0; i < Chain.Length; i++)
	{
		Entry = Chain[i];
		Text $= (i > 0 ? " > " : "") $ EntryString(Entry);
	}
	return Text;
}

static function Init()
{
	local CoopFollow Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopFollow';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

static function UIScreenStack FollowStack()
{
	local XComPlayerController PC;
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	PC = WI != none ? XComPlayerController(WI.GetALocalPlayerController()) : none;
	return (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack : none;
}

//---------------------------------------------------------------------------------------
// The message

static function array<byte> Pack(int Slot, int Batch, int Room, string Unmirrored, const out array<FollowEntry> Chain)
{
	local array<byte> Params;
	local int i;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Batch, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Room, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Unmirrored, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Chain.Length, Params);
	for (i = 0; i < Chain.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(string(Chain[i].ScreenClass), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Chain[i].ObjectID, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Chain[i].SelectedID, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(string(Chain[i].SelectedTemplate), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Chain[i].Tab, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Chain[i].Extra, Params);
	}
	return Params;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local array<byte> Params;
	local array<FollowEntry> Chain, Latest;
	local FollowEntry Entry;
	local string Unmirrored;
	local int Slot, Batch, Room, Count, i;

	if (Command != "CoopFollow")
	{
		return;
	}
	Params = RawParams;
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Batch = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Room = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Unmirrored = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	for (i = 0; i < Count; i++)
	{
		Entry.ScreenClass = name(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
		Entry.ObjectID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Entry.SelectedID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Entry.SelectedTemplate = name(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
		Entry.Tab = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Entry.Extra = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Chain.AddItem(Entry);
	}
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return;    // our own, forwarded back
	}
	Latest = default.LatestChain;
	if (!default.bHasLatest || ChainString(Chain) != ChainString(Latest))
	{
		default.bShownLogged = false;    // a follower can show a new chain in the tick it arrives: NoteShown logs it
	}
	default.bHasLatest = true;
	default.LatestSlot = Slot;
	default.LatestWant = Batch;
	default.LatestRoom = Room;
	default.LatestUnmirrored = Unmirrored;
	default.LatestChain = Chain;
	default.LatestAt = class'CoopMissionLoading'.static.ClockSeconds();
	if (default.bFollowing)
	{
		default.FollowSlot = Slot;    // control moved to another player without control here
	}
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		`XCOMNETMANAGER.SendRemoteCommand("CoopFollow", Params);    // to the other guests (guests connect only to the host)
	}
}

// The player with control whose follow messages arrive here; -1 when there is none.
static function int FollowableSlot()
{
	local int Holder, Age;

	if (class'CoopSession'.default.bHasBaton || !default.bHasLatest)
	{
		return -1;
	}
	Holder = class'CoopActivity'.static.ControlSlot();
	if (Holder < 0 || Holder == class'CoopRoster'.static.MySlot() || Holder != default.LatestSlot)
	{
		return -1;
	}
	Age = class'CoopMissionLoading'.static.ClockSeconds() - default.LatestAt;
	return (Age >= 0 && Age <= FRESH_SECONDS) ? Holder : -1;
}

//---------------------------------------------------------------------------------------
// Holder

// The holder's batch frame that carries its changes so far: the newest batch frame, or, while frames wait to be sent,
// its current frame: the next batch frame comes after it. LastBatchFrame starts at 0 on each map, and a follower's
// AppliedBatch at the history it loaded, so frames waiting since the map load need the current frame too.
static function int Want()
{
	return class'CoopSession'.default.BatchObjects.Length > 0 ? `XCOMHISTORY.GetCurrentHistoryIndex()
		: class'CoopSession'.default.LastBatchFrame;
}

// Screens of the Avenger's base view and overlays over any screen: the chain passes over them.
static function bool Skipped(UIScreen Screen)
{
	return Screen.IsA('UIAvengerHUD') || Screen.IsA('UIFacilityGrid') || Screen.IsA('UIEventNotices') || Screen.IsA('UIMouseGuard')
		|| KeptOnTop(Screen) || IsOwnScreen(Screen);
}

// UIScreenStack.ForceStackOrder keeps these screens above every screen pushed after them: a dialog box, a
// script-warning red screen and the like.
static function bool KeptOnTop(UIScreen Screen)
{
	return Screen.IsA('UIRedScreen') || Screen.IsA('UITooltipMgr') || Screen.IsA('UIDialogueBox') || Screen.IsA('UIProgressDialogue')
		|| Screen.IsA('UIMultiplayerDisconnectPopup');
}

// The screen that gets the stack's focus without the screens kept on top: the top one of the others, mouse guards
// left out. None for an empty stack.
static function UIScreen FocusScreen(UIScreenStack Stack)
{
	local UIScreen Screen;

	foreach Stack.Screens(Screen)
	{
		if (Screen != none && !KeptOnTop(Screen) && !Screen.IsA('UIMouseGuard'))
		{
			return Screen;
		}
	}
	return none;
}

static function bool IsOwnScreen(UIScreen Screen)
{
	return Screen.Class.GetPackageName() == 'WOTCCoopCampaign';
}

// Chain gets the mirrored screens of Stack bottom up, up to the first screen no family reads. Returns that screen
// (none when every screen is mirrored).
static function UIScreen ReadStack(UIScreenStack Stack, out array<FollowEntry> Chain)
{
	local UIScreen Screen;
	local FollowEntry Entry;
	local int i;

	Chain.Length = 0;
	for (i = Stack.Screens.Length - 1; i >= 0; i--)
	{
		Screen = Stack.Screens[i];
		if (Screen == none || Skipped(Screen))
		{
			continue;
		}
		Entry = NewEntry(Screen.Class.Name);
		if (!class'CoopFollowScreens'.static.Read(Screen, Entry))
		{
			return Screen;
		}
		Chain.AddItem(Entry);
	}
	return none;
}

// CoopFollowBar's timer, with WorldInfo.RealTimeSeconds.
static function HolderTick(float Now)
{
	local UIScreenStack Stack;
	local array<FollowEntry> Chain;
	local UIScreen Unread;
	local string Unmirrored, ChainText, Key;
	local int Batch, Room;

	if (!class'CoopSession'.default.bHasBaton || !class'CoopSession'.static.IsConnected() || class'CoopSession'.static.InTactical()
		|| XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		default.SentKey = "";
		default.SentChain = "";
		return;
	}
	if (Now >= default.SampledAt && Now - default.SampledAt < SAMPLE_SECONDS)
	{
		return;
	}
	default.SampledAt = Now;
	Stack = FollowStack();
	if (Stack == none)
	{
		return;
	}
	Init();
	Unread = ReadStack(Stack, Chain);
	Unmirrored = Unread != none ? class'CoopActivity'.static.TextFor(Unread) : "";
	ChainText = ChainString(Chain);
	Batch = Want();
	Room = class'CoopActivity'.static.LocalRoom();
	Key = ChainText $ "|" $ Batch $ "|" $ Room $ "|" $ Unmirrored;
	if (Key == default.SentKey && Now >= default.SentAt && Now - default.SentAt < RESEND_SECONDS)
	{
		return;
	}
	if (ChainText != default.SentChain || Batch != default.SentWant || Unmirrored != default.SentUnmirrored)
	{
		`log("follow: sent want=" $ Batch @ ChainText $ (Unmirrored != "" ? " unmirrored=" $ Unmirrored : ""),, 'CoopFollow');
	}
	default.SentKey = Key;
	default.SentAt = Now;
	default.SentChain = ChainText;
	default.SentWant = Batch;
	default.SentUnmirrored = Unmirrored;
	`XCOMNETMANAGER.SendRemoteCommand("CoopFollow", Pack(class'CoopRole'.static.LocalSlot(), Batch, Room, Unmirrored, Chain));
}

//---------------------------------------------------------------------------------------
// Follower

static function bool IsFollowing()
{
	return default.bFollowing;
}

static function Start(int Slot)
{
	local UIScreenStack Stack;

	if (default.bFollowing)
	{
		return;
	}
	Init();
	ForgetLock();
	// the flags Unlock gives back are the ones from before the first mirrored screen took the focus
	Stack = FollowStack();
	if (Stack != none)
	{
		Lock(Stack);
	}
	default.bFollowing = true;
	default.FollowSlot = Slot;
	default.Shown.Length = 0;
	default.ShownNames.Length = 0;
	default.MirroredNames.Length = 0;
	default.Changed.Length = 0;
	default.FailedChain = "";
	default.WaitLogged = -1;
	default.bShownLogged = false;
	default.CameraRoom = -1;
	default.DroppedFrames = 0;
	PauseNarratives(true);
	`log("follow: started following player" @ Slot,, 'CoopFollow');
	LogFrames();
}

// Follower: the narrative manager's bPaused, set directly (SetPaused would hide the comm link). While it is set, the
// ambient VO manager picks no musing or "needs attention" line, so it writes no "Update Played VO" frame
// (XGBaseAmbientVOMgr.IsAmbientVOAllowed and its needs-attention check). bPause false puts back the value it had.
static function PauseNarratives(bool bPause)
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	if (Pres == none || Pres.m_kNarrativeUIMgr == none)
	{
		return;
	}
	if (bPause)
	{
		default.bNarrativesWerePaused = Pres.m_kNarrativeUIMgr.bPaused;
		Pres.m_kNarrativeUIMgr.bPaused = true;
	}
	else
	{
		Pres.m_kNarrativeUIMgr.bPaused = default.bNarrativesWerePaused;
	}
}

// Closes the mirrored screens top down, gives the input back and forgets them. bToast: tell the player why.
static function StopFollowing(string Why, optional bool bToast)
{
	local UIScreenStack Stack;

	if (!default.bFollowing)
	{
		return;
	}
	Stack = FollowStack();
	if (Stack != none)
	{
		CloseFrom(Stack, 0);
		Unlock(Stack);
	}
	ForgetLock();
	if (default.CameraRoom >= 0 && `HQPRES != none)
	{
		`HQPRES.CAMLookAtNamedLocation("Base", `HQINTERPTIME);
	}
	LogFrames();
	PauseNarratives(false);
	`log("follow: stopped:" @ Why,, 'CoopFollow');
	default.bFollowing = false;
	default.bOpening = false;
	default.Shown.Length = 0;
	default.ShownNames.Length = 0;
	default.MirroredNames.Length = 0;
	default.Changed.Length = 0;
	default.FailedChain = "";
	default.WaitLogged = -1;
	default.bShownLogged = false;
	default.CameraRoom = -1;
	if (bToast)
	{
		class'CoopRoster'.static.Toast("Stopped following:" @ Why);
	}
}

// The bar's control button: as CoopBatonPanel's ask button. Following goes on until control arrives (StopWhy), so
// after a No the player still follows.
static function TakeControl()
{
	class'CoopSession'.static.RequestBaton();
}

// A new map: the screens and the stack of the last one are gone.
static function MapLoaded()
{
	default.Shown.Length = 0;
	default.ShownNames.Length = 0;
	default.CameraRoom = -1;
	ForgetLock();
	StopFollowing("a new map loaded");
}

// Why following ends now; "" while it goes on.
static function string StopWhy()
{
	local WorldInfo WI;

	if (class'CoopSession'.default.bHasBaton)
	{
		return "you have control";
	}
	if (!class'CoopSession'.static.IsConnected() || class'CoopRoster'.static.StateOf(default.FollowSlot) == class'CoopRoster'.const.PS_LEFT)
	{
		return "the connection closed";
	}
	WI = class'WorldInfo'.static.GetWorldInfo();
	if (WI == none || XComHeadquartersGame(WI.Game) == none || class'CoopSession'.static.InTactical())
	{
		return "left the Avenger";
	}
	if ((class'CoopMissionLoading'.default.bActive && !class'CoopMissionLoading'.default.bReturn && !class'CoopMissionLoading'.default.bJoin)
		|| `XCOMHISTORY.GetStartState() != none)
	{
		return "a mission starts";
	}
	return "";
}

// CoopSession.OnReceiveMergeGameState: the objects the next tick redraws on the mirrored screens.
static function Merged(XComGameState InGameState)
{
	local XComGameState_BaseObject StateObject;

	if (!default.bFollowing || InGameState == none)
	{
		return;
	}
	foreach InGameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (default.Changed.Find(StateObject.ObjectID) == INDEX_NONE)
		{
			default.Changed.AddItem(StateObject.ObjectID);
		}
	}
}

// CoopFollowBar's timer.
static function FollowerTick()
{
	local UIScreenStack Stack;
	local string Why;
	local name Change;
	local int Index, Steps;

	if (!default.bFollowing)
	{
		return;
	}
	Why = StopWhy();
	if (Why != "")
	{
		StopFollowing(Why, true);
		return;
	}
	Stack = FollowStack();
	if (Stack == none)
	{
		return;
	}
	DropClosed(Stack);
	Redraw(Stack);
	// while the chat's text input is open, no mirrored screen opens over it
	for (Steps = 0; Steps < MAX_STEPS && class'CoopChat'.static.InputScreen(Stack) == none; Steps++)
	{
		Change = NextChange(Index);
		if (Change == 'Wait')
		{
			if (default.WaitLogged != default.LatestWant)
			{
				default.WaitLogged = default.LatestWant;
				`log("follow: waiting for batch" @ default.LatestWant @ "applied=" $ class'CoopSession'.default.AppliedBatch,, 'CoopFollow');
			}
			break;
		}
		default.WaitLogged = -1;
		if (Change == 'Close')
		{
			CloseFrom(Stack, Index);
		}
		else if (Change == 'Select')
		{
			SelectShown(Stack, Index);
		}
		else
		{
			if (Change == 'Open')
			{
				OpenEntry(Stack, Index);    // one screen per tick: the next one opens over it once it stands
			}
			break;
		}
	}
	CameraTick(Stack);
	Lock(Stack);
	NoteShown();
}

// How many shown entries (bottom up) the wanted chain keeps: the entries up to the first of another screen class.
// Reselect gets the kept entries whose selection differs.
static function int Plan(const out array<FollowEntry> ShownChain, const out array<FollowEntry> Wanted, out array<int> Reselect)
{
	local int Keep;

	Keep = 0;
	Reselect.Length = 0;
	while (Keep < ShownChain.Length && Keep < Wanted.Length && ShownChain[Keep].ScreenClass == Wanted[Keep].ScreenClass)
	{
		if (ShownChain[Keep] != Wanted[Keep])
		{
			Reselect.AddItem(Keep);
		}
		Keep++;
	}
	return Keep;
}

// The latest chain, up to the entry that could not open while the chain stays the same.
static function array<FollowEntry> WantedChain()
{
	local array<FollowEntry> Chain;

	Chain = default.LatestChain;
	if (default.FailedChain != "" && default.FailedChain == ChainString(Chain) && default.FailedAt < Chain.Length)
	{
		Chain.Length = default.FailedAt;
	}
	return Chain;
}

// The follower's next step toward the wanted chain: 'Close' (the shown screens from Index up), 'Select' (shown entry
// Index takes the wanted selection), 'Open' (wanted entry Index), 'Wait' (the holder's batch with the changes these
// screens show has not merged here yet) or '' (the shown chain is the wanted one).
static function name NextChange(out int Index)
{
	local array<FollowEntry> ShownChain, Wanted;
	local array<int> Reselect;
	local int Keep;

	if (!default.bHasLatest)
	{
		return '';
	}
	ShownChain = default.Shown;
	Wanted = WantedChain();
	Keep = Plan(ShownChain, Wanted, Reselect);
	if (Keep == ShownChain.Length && Keep == Wanted.Length && Reselect.Length == 0)
	{
		return '';
	}
	if (class'CoopSession'.default.AppliedBatch < default.LatestWant)
	{
		return 'Wait';
	}
	if (ShownChain.Length > Keep)
	{
		Index = Keep;
		return 'Close';
	}
	if (Reselect.Length > 0)
	{
		Index = Reselect[0];
		return 'Select';
	}
	Index = Keep;
	return 'Open';
}

static function array<name> StackNames(UIScreenStack Stack)
{
	local array<name> Names;
	local UIScreen Screen;

	foreach Stack.Screens(Screen)
	{
		if (Screen != none)
		{
			Names.AddItem(Screen.Name);
		}
	}
	return Names;
}

static function UIScreen FindScreen(UIScreenStack Stack, name ScreenName)
{
	local UIScreen Screen;

	foreach Stack.Screens(Screen)
	{
		if (Screen != none && Screen.Name == ScreenName)
		{
			return Screen;
		}
	}
	return none;
}

// The screens in After and not in Before are mirrored.
static function RecordPushed(const out array<name> Before, const out array<name> After)
{
	local name ScreenName;

	foreach After(ScreenName)
	{
		if (Before.Find(ScreenName) == INDEX_NONE && default.MirroredNames.Find(ScreenName) == INDEX_NONE)
		{
			default.MirroredNames.AddItem(ScreenName);
		}
	}
}

// Forgets the shown entries from the first one whose screen left the stack.
static function DropClosed(UIScreenStack Stack)
{
	local int i;

	for (i = 0; i < default.ShownNames.Length; i++)
	{
		if (FindScreen(Stack, default.ShownNames[i]) == none)
		{
			default.Shown.Length = i;
			default.ShownNames.Length = i;
			return;
		}
	}
}

// Closes the shown screens from Index up, top down.
static function CloseFrom(UIScreenStack Stack, int Index)
{
	local UIScreen Screen;
	local int i;

	for (i = default.Shown.Length - 1; i >= Index; i--)
	{
		Screen = FindScreen(Stack, default.ShownNames[i]);
		if (Screen != none)
		{
			class'CoopFollowScreens'.static.Close(Screen);
			if (FindScreen(Stack, default.ShownNames[i]) != none)
			{
				`log("follow: could not close" @ Screen.Class.Name,, 'CoopFollow');
			}
		}
		default.Shown.Remove(i, 1);
		default.ShownNames.Remove(i, 1);
	}
}

// UIScreenStack.Push takes the focus from the stack's top screen. While a screen kept on top (KeptOnTop) is the top
// screen, it loses the focus instead, and the screen under the new one keeps it and the parts it hides without it (a
// room's header, staff slots and Upgrade button: UIFacility.OnLoseFocus). That screen loses the focus here first, as
// Push takes it from the top screen before the new one initialises.
static function OpenEntry(UIScreenStack Stack, int Index)
{
	local array<FollowEntry> Wanted;
	local array<name> Before, After;
	local FollowEntry Entry;
	local UIScreen Screen, Covered;

	Wanted = WantedChain();
	Entry = Wanted[Index];
	Before = StackNames(Stack);
	if (Stack.Screens.Length > 0 && Stack.Screens[0] != none && KeptOnTop(Stack.Screens[0]))
	{
		Covered = FocusScreen(Stack);
	}
	if (Covered != none)
	{
		LoseFocus(Stack, Covered);
	}
	default.bOpening = true;
	Screen = class'CoopFollowScreens'.static.Open(Entry);
	default.bOpening = false;
	After = StackNames(Stack);
	RecordPushed(Before, After);
	if (Covered != none && FocusScreen(Stack) == Covered)
	{
		// nothing opened over it
		Covered.OnReceiveFocus();
		Covered.SignalOnReceiveFocus();
	}
	if (Screen == none)
	{
		`log("follow: could not open" @ EntryString(Entry),, 'CoopFollow');
		default.FailedAt = Index;
		default.FailedChain = ChainString(default.LatestChain);
		return;
	}
	if (default.MirroredNames.Find(Screen.Name) == INDEX_NONE)
	{
		default.MirroredNames.AddItem(Screen.Name);
	}
	default.Shown.AddItem(Entry);
	default.ShownNames.AddItem(Screen.Name);
}

// What UIScreenStack.Push does to its top screen: the screen loses the focus, and so does a mouse guard under it.
static function LoseFocus(UIScreenStack Stack, UIScreen Screen)
{
	local int i;

	Screen.OnLoseFocus();
	Screen.SignalOnLoseFocus();
	i = Stack.Screens.Find(Screen) + 1;
	if (i < Stack.Screens.Length && UIMouseGuard(Stack.Screens[i]) != none)
	{
		Stack.Screens[i].OnLoseFocus();
		Stack.Screens[i].SignalOnLoseFocus();
	}
}

// Selects the wanted entry Index on its shown screen; closes the screens from there up when the screen cannot.
static function SelectShown(UIScreenStack Stack, int Index)
{
	local array<FollowEntry> Wanted;
	local array<name> Before, After;
	local FollowEntry Entry;
	local UIScreen Screen;
	local bool bSelected;

	Wanted = WantedChain();
	Entry = Wanted[Index];
	Screen = FindScreen(Stack, default.ShownNames[Index]);
	Before = StackNames(Stack);
	default.bOpening = true;
	bSelected = Screen != none && class'CoopFollowScreens'.static.Select(Screen, Entry);
	default.bOpening = false;
	After = StackNames(Stack);
	RecordPushed(Before, After);
	if (bSelected)
	{
		default.Shown[Index] = Entry;
	}
	else
	{
		CloseFrom(Stack, Index);
	}
}

// Each mirrored screen redraws the objects the merges since the last tick changed.
static function Redraw(UIScreenStack Stack)
{
	local array<int> ChangedIDs;
	local FollowEntry Entry;
	local UIScreen Screen;
	local int i;

	if (default.Changed.Length == 0)
	{
		return;
	}
	ChangedIDs = default.Changed;
	default.Changed.Length = 0;
	for (i = 0; i < default.Shown.Length; i++)
	{
		Screen = FindScreen(Stack, default.ShownNames[i]);
		if (Screen != none)
		{
			Entry = default.Shown[i];
			class'CoopFollowScreens'.static.Redraw(Screen, Entry, ChangedIDs);
		}
	}
}

// The camera a room moves to: the facility screen's own camera, else the room's.
static function LookAtRoom(int MapIndex, int Holder)
{
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_FacilityXCom Facility;
	local string Tag;

	Room = `XCOMHQ.GetRoom(MapIndex);
	if (Room == none)
	{
		return;
	}
	Facility = Room.GetFacility();
	if (Facility != none && Facility.GetMyTemplate().UIFacilityClass != none)
	{
		Tag = Facility.GetMyTemplate().UIFacilityClass.default.CameraTag;
	}
	if (Tag != "")
	{
		`HQPRES.CAMLookAtNamedLocation(Tag, `HQINTERPTIME);
	}
	else
	{
		`HQPRES.CAMLookAtRoom(Room, `HQINTERPTIME);
	}
	`log("follow: camera to room" @ MapIndex @ "(" $ (Facility != none ? Facility.GetMyTemplate().DisplayName : "no facility") $ ") of player" @ Holder,, 'CoopFollow');
}

// The camera turns to the holder's room while no mirrored room screen sets it, and back to the whole Avenger.
static function CameraTick(UIScreenStack Stack)
{
	local int Room, i;

	Room = default.bHasLatest ? default.LatestRoom : -1;
	for (i = 0; i < default.ShownNames.Length; i++)
	{
		if (UIFacility(FindScreen(Stack, default.ShownNames[i])) != none)
		{
			default.CameraRoom = Room;
			return;
		}
	}
	if (Room == default.CameraRoom)
	{
		return;
	}
	if (Room >= 0)
	{
		LookAtRoom(Room, default.FollowSlot);
	}
	else
	{
		`HQPRES.CAMLookAtNamedLocation("Base", `HQINTERPTIME);
		`log("follow: camera back to the whole Avenger",, 'CoopFollow');
	}
	default.CameraRoom = Room;
}

// Every screen of the stack but the mod's own and the chat's text input loses the focus and the mouse (the first
// flags of each are kept for Unlock), and the stack takes no input. While the chat's text input has the focus
// (FocusScreen), the stack takes input: the text input consumes every key there. Runs each tick: screens the game or
// the mirrored screens push get locked too.
static function Lock(UIScreenStack Stack)
{
	local UIScreen Screen, Chat;

	if (!default.bGateSaved)
	{
		default.bGateSaved = true;
		default.bGateWas = Stack.IsInputBlocked;
	}
	Chat = class'CoopChat'.static.InputScreen(Stack);
	Stack.IsInputBlocked = Chat == none || FocusScreen(Stack) != Chat;
	foreach Stack.Screens(Screen)
	{
		if (Screen == none || Screen == Chat || IsOwnScreen(Screen))
		{
			continue;
		}
		if (default.LockNames.Find(Screen.Name) == INDEX_NONE)
		{
			default.LockNames.AddItem(Screen.Name);
			default.LockFlags.AddItem((Screen.bIsFocused ? 1 : 0) + (Screen.bProcessMouseEventsIfNotFocused ? 2 : 0));
		}
		Screen.bIsFocused = false;
		Screen.bProcessMouseEventsIfNotFocused = false;
	}
}

// Each locked screen gets back the flags it had before the lock. The top screen also gets the focus: the stack's
// last Pop gave it the focus (UIScreenStack.Pop), and Lock took it again. Its first flags can be older than that,
// for example when a dialog held the focus as following started.
static function Unlock(UIScreenStack Stack)
{
	local UIScreen Screen, Top;
	local int i;

	Top = Stack.GetCurrentScreen();
	foreach Stack.Screens(Screen)
	{
		i = Screen != none ? default.LockNames.Find(Screen.Name) : INDEX_NONE;
		if (i != INDEX_NONE)
		{
			Screen.bIsFocused = Screen == Top || (default.LockFlags[i] & 1) != 0;
			Screen.bProcessMouseEventsIfNotFocused = (default.LockFlags[i] & 2) != 0;
		}
	}
	if (default.bGateSaved)
	{
		Stack.IsInputBlocked = default.bGateWas;
	}
}

static function ForgetLock()
{
	default.LockNames.Length = 0;
	default.LockFlags.Length = 0;
	default.bGateSaved = false;
}

static function NoteShown()
{
	local array<FollowEntry> ShownChain, Latest;
	local string Text;

	ShownChain = default.Shown;
	Latest = default.LatestChain;
	Text = ChainString(ShownChain);
	if (default.bHasLatest && Text == ChainString(Latest))
	{
		if (!default.bShownLogged)
		{
			default.bShownLogged = true;
			`log("follow: shown" @ Text,, 'CoopFollow');
		}
	}
	else
	{
		default.bShownLogged = false;
	}
}

// The follower shows the latest chain, and that chain ends with a TopClass screen ('base': is empty).
static function bool ShowsLatest(name TopClass)
{
	local array<FollowEntry> ShownChain, Latest;

	if (!default.bFollowing || !default.bHasLatest)
	{
		return false;
	}
	ShownChain = default.Shown;
	Latest = default.LatestChain;
	if (ChainString(ShownChain) != ChainString(Latest))
	{
		return false;
	}
	return TopClass == 'base' ? Latest.Length == 0 : (Latest.Length > 0 && Latest[Latest.Length - 1].ScreenClass == TopClass);
}

// A screen this follower opened or pushed while opening one. Another instance of the same class is not.
static function bool IsMirrored(UIScreen Screen)
{
	return default.bOpening || (Screen != none && IsMirroredName(Screen.Name));
}

static function bool IsMirroredName(name ScreenName)
{
	return default.MirroredNames.Find(ScreenName) != INDEX_NONE;
}

// The topmost shown screen; none when the follower shows none.
static function UIScreen TopMirrored()
{
	local UIScreenStack Stack;

	Stack = FollowStack();
	if (Stack == none || default.ShownNames.Length == 0)
	{
		return none;
	}
	return FindScreen(Stack, default.ShownNames[default.ShownNames.Length - 1]);
}

// The stack bottom up as the holder reads it, with the class of the first screen no family reads at its end.
static function string StackChain()
{
	local UIScreenStack Stack;
	local array<FollowEntry> Chain;
	local UIScreen Unread;

	Stack = FollowStack();
	if (Stack == none)
	{
		return "none";
	}
	Unread = ReadStack(Stack, Chain);
	return ChainString(Chain) $ (Unread != none ? " > " $ Unread.Class.Name : "");
}

static function int LocalFrames()
{
	return `XCOMHISTORY.GetNumGameStates() - class'CoopSession'.default.RemoteFrames;
}

// The follower's history: all frames, those the holder's merges and aligns added, the others (its own), and the frames
// its mirrored screens tried to write since following started (dropped, CoopStrategyRuleset).
static function LogFrames()
{
	`log("follow: frames history=" $ `XCOMHISTORY.GetNumGameStates() @ "remote=" $ class'CoopSession'.default.RemoteFrames
		@ "local=" $ LocalFrames() @ "dropped=" $ default.DroppedFrames,, 'CoopFollow');
}
