//---------------------------------------------------------------------------------------
//  FILE:    CoopScriptTest.uc
//  PURPOSE: One script test (CoopScriptTestsCommandlet, CoopTemplateTests). Run() builds the campaign state it
//           needs in the history RunTests made for it, calls the mod's code, and checks the result: the first
//           expectation that does not hold is the test's failure. Each test's header names its break: the change
//           to the mod that turns it red. The mod's static state (config defaults) lasts for the whole run, so a
//           test sets every default it reads.
//---------------------------------------------------------------------------------------
class CoopScriptTest extends Object abstract;

var string Failure;
var string SkipReason;

function Run();

// Runs each test of Tests that Names lists (every test when Names is empty), each with a new history and managers.
// For each test it logs "ScriptUnit: RUN <name>", then "ScriptUnit: PASS <name>", "ScriptUnit: FAIL <name>: <detail>"
// or "ScriptUnit: SKIP <name>: <why>"; "ScriptUnit: done ..." follows the last test (coopkit.scriptunit reads them).
// Returns the number of tests that failed.
static function int RunTests(array< class<CoopScriptTest> > Tests, array<string> Names)
{
	local class<CoopScriptTest> TestClass;
	local CoopScriptTest Test;
	local string TestName;
	local int Passed, Failed, Skipped;

	foreach Tests(TestClass)
	{
		TestName = Mid(string(TestClass.Name), Len("CoopTest_"));
		if (Names.Length > 0 && Names.Find(TestName) == INDEX_NONE)
		{
			continue;
		}
		`log("RUN" @ TestName,, 'ScriptUnit');
		NewEngineState();
		Test = new TestClass;
		Test.Run();
		if (Test.Failure != "")
		{
			Failed++;
			`log("FAIL" @ TestName $ ":" @ Test.Failure,, 'ScriptUnit');
		}
		else if (Test.SkipReason != "")
		{
			Skipped++;
			`log("SKIP" @ TestName $ ":" @ Test.SkipReason,, 'ScriptUnit');
		}
		else
		{
			Passed++;
			`log("PASS" @ TestName,, 'ScriptUnit');
		}
	}
	`log("done passed=" $ Passed @ "failed=" $ Failed @ "skipped=" $ Skipped,, 'ScriptUnit');
	return Failed;
}

static function NewEngineState()
{
	local XComEditorEngine Engine;
	local WorldInfo WI;

	Engine = XComEditorEngine(class'Engine'.static.GetEngine());
	Engine.CreateGameStateHistory();
	Engine.EventManager = new class'X2EventManager';
	Engine.CardManager = new class'X2CardManager';
	Engine.GameStateNetworkManager = new class'XComGameStateNetworkManager';
	WI = class'WorldInfo'.static.GetWorldInfo();
	if (WI != none)
	{
		WI.Game = none;    // a test's ruleset (HostRuleset) ends with the test
	}
	QuietOff();
}

// No running mission, test clock, quiet rejoin, hold, cut or ledger entry on either side (CoopQuietLink, CoopLedger),
// with the ini's settings. Before each test: a test of either class leaves none of it to the next.
static function QuietOff()
{
	class'CoopQuietLink'.default.PulseSeconds = 0.5;
	class'CoopQuietLink'.default.QuickDeafSeconds = 2.0;
	class'CoopQuietLink'.default.HostGapSeconds = 1.5;
	class'CoopQuietLink'.default.RejoinGiveUpSeconds = 12;
	class'CoopQuietLink'.default.HoldMinUnheard = 1.5;
	class'CoopQuietLink'.default.HoldMaxUnheard = 20;
	class'CoopQuietLink'.default.HoldSeconds = 12;
	class'CoopQuietLink'.default.bTestInMission = false;
	class'CoopQuietLink'.default.bTestClock = false;
	class'CoopQuietLink'.default.TestNow = 0;
	class'CoopQuietLink'.default.PulseAt = 0;
	class'CoopQuietLink'.default.SentNumbers.Length = 0;
	class'CoopQuietLink'.default.SentTimes.Length = 0;
	class'CoopQuietLink'.default.HostBeatAt = 0;
	class'CoopQuietLink'.default.CountFrom = 0;
	class'CoopQuietLink'.default.MarkAnswerAt = 0;
	class'CoopQuietLink'.default.HostPieces = 0;
	class'CoopQuietLink'.default.PieceAt = 0;
	class'CoopQuietLink'.default.HostWaiting = 0;
	class'CoopQuietLink'.default.WaitWhy = "";
	class'CoopQuietLink'.default.bQuiet = false;
	class'CoopQuietLink'.default.bTeardownDue = false;
	class'CoopQuietLink'.default.bForceDue = false;
	class'CoopQuietLink'.default.QuietAt = 0;
	class'CoopQuietLink'.default.DetectAge = 0;
	class'CoopQuietLink'.default.HeardSlots.Length = 0;
	class'CoopQuietLink'.default.HeardTimes.Length = 0;
	class'CoopQuietLink'.default.HeldSlots.Length = 0;
	class'CoopQuietLink'.default.HeldAt.Length = 0;
	class'CoopQuietLink'.default.BackSlots.Length = 0;
	class'CoopQuietLink'.default.PieceSlots.Length = 0;
	class'CoopQuietLink'.default.PieceTotals.Length = 0;
	class'CoopQuietLink'.default.PieceWaiting.Length = 0;
	class'CoopQuietLink'.default.StallSlot = 0;
	class'CoopQuietLink'.default.StallAtGrant = 0;
	class'CoopQuietLink'.default.bStallLogged = false;
	class'CoopQuietLink'.default.bTestAckRejoin = false;
	class'CoopLedger'.default.NextSeq = 0;
	class'CoopLedger'.default.EchoedSeq = 0;
	class'CoopLedger'.default.Entries.Length = 0;
	class'CoopLedger'.default.ResendWait = 0;
	class'CoopLedger'.default.FrameBase.Length = 0;
	class'CoopLedger'.default.FrameBaseSeq = 0;
	class'CoopLedger'.default.AppliedSlots.Length = 0;
	class'CoopLedger'.default.AppliedSeqs.Length = 0;
	class'CoopLedger'.default.PendingSlot = -1;
	class'CoopLedger'.default.PendingSeq = 0;
	class'CoopLedger'.default.PendingCommand = "";
	class'CoopLedger'.default.FrameSlots.Length = 0;
	class'CoopLedger'.default.FrameSeqs.Length = 0;
	class'CoopLedger'.default.FrameEnds.Length = 0;
	class'CoopLedger'.default.FrozenSlots.Length = 0;
	class'CoopLedger'.default.FrozenEchoes.Length = 0;
	class'CoopLedger'.default.bTestNoDedupe = false;
	class'CoopLedger'.default.bTestNoResend = false;
}

// A running mission (CoopQuietLink.InMission) on a test clock at 100 s, no transfer under way
static function QuietMission()
{
	class'CoopQuietLink'.default.bTestInMission = true;
	class'CoopQuietLink'.default.bTestClock = true;
	class'CoopQuietLink'.default.TestNow = 100;
	class'CoopHistoryPacer'.default.bRunning = false;
}

// The test clock of CoopQuietLink reads Seconds
static function SetNow(float Seconds)
{
	class'CoopQuietLink'.default.TestNow = Seconds;
}

// The host's "CoopSeq"(slot, seq, command, frame end, resend), as the host's ledger receives it
static function SeqIn(int Slot, int Seq, string Command, optional int FrameEnd, optional bool bResend)
{
	local CoopLedger Listener;
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Seq, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Command, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FrameEnd, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bResend ? 1 : 0, Params);
	Listener = new class'CoopLedger';
	Listener.OnRemoteCommand("CoopSeq", Params);
}

// The numbers and commands of the "CoopSeq" lines Net holds, from index From on, as "seq:command:resend ..."
static function string SeqsSent(CoopTestNet Net, optional int From)
{
	local array<byte> Params;
	local string Text, Command;
	local int i, Seq;

	for (i = From; i < Net.Sent.Length; i++)
	{
		if (Net.Sent[i].Command != "CoopSeq")
		{
			continue;
		}
		Params = Net.Sent[i].Params;
		class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Command = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Text $= (Text == "" ? "" : " ") $ Seq $ ":" $ Command $ ":" $ class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	}
	return Text;
}

// A ruleset that adds each frame the mod submits to the history, as the host's game on the Avenger does: a commandlet
// has none, and a frame submitted without one is lost.
static function HostRuleset()
{
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	WI.Game = WI.Spawn(class'CoopTestGame');
}

function Expect(bool bHolds, string What)
{
	if (!bHolds && Failure == "")
	{
		Failure = What;
	}
}

function ExpectInt(string What, int Actual, int Expected)
{
	Expect(Actual == Expected, What $ ":" @ Actual $ ", expected" @ Expected);
}

function ExpectInts(string What, array<int> Actual, array<int> Expected)
{
	Expect(IntList(Actual) == IntList(Expected), What $ ": [" $ IntList(Actual) $ "], expected [" $ IntList(Expected) $ "]");
}

static function string IntList(array<int> Values)
{
	local string Out;
	local int i;

	for (i = 0; i < Values.Length; i++)
	{
		Out $= (i > 0 ? "," : "") $ Values[i];
	}
	return Out;
}

static function array<int> Ints(int A, optional int B = -999, optional int C = -999, optional int D = -999, optional int E = -999)
{
	local array<int> Values;

	Values.AddItem(A);
	if (B != -999)
	{
		Values.AddItem(B);
	}
	if (C != -999)
	{
		Values.AddItem(C);
	}
	if (D != -999)
	{
		Values.AddItem(D);
	}
	if (E != -999)
	{
		Values.AddItem(E);
	}
	return Values;
}

// A remote command's parameters: one int, as the sender's AddCommandParam_Int writes it
static function array<byte> IntParam(int Value)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
	return Params;
}

// A remote command's parameters: ints, as the sender's AddCommandParam_Int writes them
static function array<byte> IntParams(array<int> Values)
{
	local array<byte> Params;
	local int Value;

	foreach Values(Value)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
	}
	return Params;
}

// A network that keeps the remote commands the mod sends, for the rest of the test
static function CoopTestNet TestNet()
{
	local CoopTestNet Net;

	Net = new class'CoopTestNet';
	XComEditorEngine(class'Engine'.static.GetEngine()).GameStateNetworkManager = Net;
	return Net;
}

// A guest in slot 1 connected to the host, with nothing loading or paced, a kept log with no line (CoopGuestLog) that
// no file holds, no send under way and a full budget for this second (CoopGuestLogLink). Lines the test or the mod
// logs from here on are kept.
static function GuestLogGuest(CoopTestNet Net)
{
	Net.bClientConnection = true;
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 1000;
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopGuestLog'.default.bTestNoDisk = true;
	class'CoopGuestLog'.default.bPersist = true;
	class'CoopGuestLog'.default.Session = "20261207-120000";
	class'CoopGuestLog'.default.Lines.Length = 0;
	class'CoopGuestLog'.default.FirstLineNo = 0;
	class'CoopGuestLog'.default.FirstOffset = 0;
	class'CoopGuestLog'.default.EndOffset = 0;
	class'CoopGuestLog'.default.AckedTo = 0;
	class'CoopGuestLog'.default.SegStarts.Length = 0;
	class'CoopGuestLog'.default.bCursorPrev = false;
	class'CoopGuestLog'.default.CursorNo = 0;
	class'CoopGuestLog'.default.CursorOffset = 0;
	class'CoopGuestLog'.static.ForgetPrevious();
	class'CoopGuestLogLink'.default.bSending = false;
	class'CoopGuestLogLink'.default.bPrevWanted = false;
	class'CoopGuestLogLink'.default.bCurWanted = false;
	class'CoopGuestLogLink'.default.Budget = class'CoopGuestLogLink'.const.CHUNKS_PER_TICK;
	class'CoopGuestLogLink'.default.RecvSession.Length = 0;
}

// Count lines of Width characters kept in the guest's log
static function KeepGuestLines(int Count, int Width)
{
	local string Text;
	local int i;

	while (Len(Text) < Width)
	{
		Text $= "0123456789";
	}
	for (i = 0; i < Count; i++)
	{
		class'CoopGuestLog'.static.Keep("CoopTest", Left(Text, Width));
	}
}

// The guest's kept log as a send carries it: each line with its line feed
static function string GuestStream()
{
	local string Out;
	local int i;

	for (i = 0; i < class'CoopGuestLog'.default.Lines.Length; i++)
	{
		Out $= class'CoopGuestLog'.default.Lines[i] $ Chr(10);
	}
	return Out;
}

// The "CoopLogChunk" commands sent since the test's network began, each as "offset n/m kind" and its text
static function GuestChunks(CoopTestNet Net, out array<string> Heads, out array<string> Texts)
{
	local array<byte> Params;
	local string Head;
	local int i;

	Heads.Length = 0;
	Texts.Length = 0;
	for (i = 0; i < Net.Sent.Length; i++)
	{
		if (Net.Sent[i].Command != "CoopLogChunk")
		{
			continue;
		}
		Params = Net.Sent[i].Params;
		class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);       // slot
		class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);    // session
		Head = string(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
		Head @= string(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
		Head $= "/" $ class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Head @= string(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
		Heads.AddItem(Head);
		Texts.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params));
	}
}

// The host's answers to chunks 1 to Last of the guest's send
static function AnswerGuestChunks(int Last)
{
	local int N;

	for (N = class'CoopGuestLogLink'.default.AckedN + 1; N <= Last; N++)
	{
		class'CoopGuestLogLink'.static.Acked(1, class'CoopGuestLogLink'.default.SendSession, N);
	}
}

// A baton test on player Me's machine; Connected: the host's guests. Its slot is LocalSlotOverride, with no slot from a
// host's answer. Nobody holds control here, and nothing is asked, granted, held or waiting to be sent. A commandlet has
// no world to run the flush timer (bFlushScheduled).
static function BatonPlayers(int Me, optional array<int> Connected)
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = Me;
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.ConnectedSlots = Connected;
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bTearDownPending = false;
	class'CoopLink'.default.DropReason = "";
	HeartbeatIdle();    // no host heard: a guest's sends go out (CoopHeartbeat.HostLive)
	class'CoopSession'.default.TestBatchHoldSeconds = 0;
	class'CoopSession'.default.BatchHeldUntil = 0;
	class'CoopRoster'.default.HoldSince = 0;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopBatonPrompt'.default.bOpen = false;
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bRequestSent = false;
	class'CoopSession'.default.bRequestQueued = false;
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.default.bPassOnGrant = false;
	class'CoopSession'.default.bGrantAfterFlush = false;
	class'CoopSession'.default.bGrantRequested = false;
	class'CoopSession'.default.HolderSlot = 0;
	class'CoopSession'.default.RelayObjects.Length = 0;
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.bFlushScheduled = true;
	class'CoopSession'.default.LastRemoteFrameTime = -100;    // no remote frame lately: a grant that caught up is taken
}

// "CoopBatonGrant" number Epoch to player ToSlot, from player Giver, a holder whose campaign is this history
static function array<byte> GrantParams(int Epoch, int ToSlot, int Giver)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Epoch, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(class'CoopSession'.static.Fingerprint(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopSession'.static.MaxObjectID(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ToSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Giver, Params);
	return Params;
}

function ExpectText(string What, string Actual, string Part)
{
	Expect(InStr(Actual, Part) != INDEX_NONE, What $ ": \"" $ Actual $ "\", expected it to contain \"" $ Part $ "\"");
}

// The toasts queued since the test cleared CoopRoster.Toasts, joined with " | "
static function string Toasts()
{
	local string Out;
	local int i;

	for (i = 0; i < class'CoopRoster'.default.Toasts.Length; i++)
	{
		Out $= (Out == "" ? "" : " | ") $ class'CoopRoster'.default.Toasts[i].Text;
	}
	return Out;
}

function ExpectStr(string What, string Actual, string Expected)
{
	Expect(Actual == Expected, What $ ": \"" $ Actual $ "\", expected \"" $ Expected $ "\"");
}

// A strategy clock on day Day of March 2035, Seconds into the day
static function TDateTime MarchDay(int Day, float Seconds)
{
	local TDateTime Time;

	Time.m_iYear = 2035;
	Time.m_iMonth = 3;
	Time.m_iDay = Day;
	Time.m_fTime = Seconds;
	return Time;
}

// The holder's last clock (CoopGeoWatch, "CoopGeoTime"), received Age seconds ago
static function HolderClock(TDateTime Sent, int Age)
{
	class'CoopGeoWatch'.default.bHaveHostTime = true;
	class'CoopGeoWatch'.default.HostTime = Sent.m_fTime;
	class'CoopGeoWatch'.default.HostDay = Sent.m_iDay;
	class'CoopGeoWatch'.default.HostMonth = Sent.m_iMonth;
	class'CoopGeoWatch'.default.HostYear = Sent.m_iYear;
	class'CoopGeoWatch'.default.HostAt = class'CoopMissionLoading'.static.ClockSeconds() - Age;
}

function ExpectTime(string What, TDateTime Actual, TDateTime Expected)
{
	ExpectStr(What, TimeText(Actual), TimeText(Expected));
}

static function string TimeText(TDateTime Time)
{
	return Time.m_iYear $ "-" $ Time.m_iMonth $ "-" $ Time.m_iDay $ "+" $ int(Time.m_fTime) $ "s";
}

// The labels of the JOIN CO-OP screen's host buttons, in order, joined with " / "
static function string HostLabels(array<CoopGuestMemory.RecentHost> Hosts)
{
	local string Out;
	local int i;

	for (i = 0; i < Hosts.Length; i++)
	{
		Out $= (i > 0 ? " / " : "") $ class'CoopJoinScreen'.static.HostLabel(Hosts[i]);
	}
	return Out;
}

// The host in a mission, no guest connected, no wait, a server for direct IP. Default settings: WaitForGuestsSeconds 120.
static function HostInMission()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopLink'.default.bMissionRunning = true;
	class'CoopLink'.default.bCampaignWait = false;
	class'CoopLink'.default.bReopenAfterReturn = false;
	class'CoopLink'.default.bHostSteam = false;
	class'CoopLink'.default.WaitForGuestsSeconds = 120;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopTacticalNet'.default.MissionAckSlots.Length = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopStatusLine'.default.bTransferSave = false;
	class'CoopDropWait'.static.Reset();
}

// CoopRole's roll call, which no connected guest answers, then CoopLink's tick
static function RollCallUnanswered()
{
	class'CoopRole'.default.RollToken = 1;
	class'CoopRole'.default.RollReplies.Length = 0;
	class'CoopRole'.static.RollCallDone();
	class'CoopDropWait'.static.Tick();
}

// The host in a mission with guest Slot watching it (its "CoopWatching" is in), then that guest's connection closes.
static function DropGuestInMission(int Slot)
{
	local CoopDropWait Listener;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Ints(Slot);
	Listener = new class'CoopDropWait';
	Listener.OnRemoteCommand("CoopWatching", IntParam(Slot));
	RollCallUnanswered();
}

// The host in a shared XCom turn with the guests Watching connected and watching the mission; nobody holds the token,
// waits for it or is ready.
static function SharedTurnHost(array<int> Watching)
{
	local CoopDropWait Listener;
	local int Slot;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Watching;
	Listener = new class'CoopDropWait';
	foreach Watching(Slot)
	{
		Listener.OnRemoteCommand("CoopWatching", IntParam(Slot));
	}
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
}

// The host in the aliens' turn (an initiative outside the shared turn) with the guests Connected connected; the guests
// Holding hold the mission. The guests have the frames up to 3, the last send went up to 9, nothing is in flight.
static function AlienTurnHost(array<int> Connected, array<int> Holding)
{
	local int Slot;

	SharedTurnHost(Connected);
	foreach Holding(Slot)
	{
		class'CoopDropWait'.static.NoteMissionAck(Slot);
	}
	class'CoopSharedTurn'.default.bTurnActive = false;
	class'CoopSharedTurn'.default.bAlienTurn = true;
	class'CoopSharedTurn'.default.SyncedFrames = 4;
	class'CoopSharedTurn'.default.SentFrames = 10;
}

// The host of a shared XCom turn waits for the guests Watching to show the frames of query 3, which it asked Waited
// seconds ago; ShownWaitSeconds 30, ShownCapSeconds 300.
static function SharedShowWait(array<int> Watching, int Waited)
{
	SharedTurnHost(Watching);
	class'CoopSharedTurn'.default.ShownWaitSeconds = 30;
	class'CoopSharedTurn'.default.ShownCapSeconds = 300;
	class'CoopSharedTurn'.default.ShowEpoch = 3;
	class'CoopSharedTurn'.default.ShownMissing = Watching;
	class'CoopSharedTurn'.default.ShownSince = class'CoopSharedTurn'.static.Now() - Waited;
	class'CoopSharedTurn'.default.ProgressAt.Length = 4;
	class'CoopSharedTurn'.default.ProgressFrame.Length = 4;
}

// Player Me's guest machine in a shared XCom turn: it holds nothing, asks for nothing and keeps nothing.
static function SharedTurnGuest(int Me)
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = Me;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
}

// The host's "CoopTokenState" in a running shared turn: Holder holds the token (-1: nobody), Queue waits for it, the host
// is in Phase (CoopSharedTurn.PHASE_FREE when left out), nobody is ready, the turn waits for Left players. bEnded: the
// shared turn ended.
static function array<byte> TokenStateParams(int Holder, array<int> Queue, optional int Phase, optional int Left, optional bool bEnded)
{
	local array<byte> Params;
	local int Slot;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bEnded ? 0 : 1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Holder, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Phase, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Queue.Length, Params);
	foreach Queue(Slot)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Left, Params);
	return Params;
}

// This machine's player confirms an action of soldier Unit without the token, as the submission gate does
// (CoopSharedTurn.MayCommit): the action is kept, shows as the player's order, and the player asks for the token. No
// toast waits. The context has only its soldier.
static function XComGameStateContext_Ability KeepOrder(int Unit)
{
	local XComGameStateContext_Ability Context;

	class'CoopRoster'.default.Toasts.Length = 0;
	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject.ObjectID = Unit;
	class'CoopSharedTurn'.static.KeepPending(Context, none, false);
	class'CoopSharedTurn'.static.RequestToken();
	return Context;
}

// The host before any guest's hello in this process: no guest connected, no connection closed, no roll call, no mission
// running and no server closed for a mission's build or its return, the mod check off, no partner heard
// (HeartbeatIdle). WaitForGuestsSeconds 120.
static function HostBeforeHellos()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopRole'.default.RollToken = 0;
	class'CoopJoin'.default.bGateJoinOnMods = false;
	class'CoopJoin'.default.HelloNonces.Length = 0;
	class'CoopJoin'.default.HelloSlots.Length = 0;
	class'CoopJoin'.default.HelloClosed.Length = 0;
	class'CoopJoin'.default.ClosedCount = 0;
	class'CoopJoin'.default.NewPlayerSlots.Length = 0;
	class'CoopJoin'.default.ApprovalNonces.Length = 0;
	class'CoopJoin'.default.WaitNonces.Length = 0;
	class'CoopJoin'.default.WaitWants.Length = 0;
	class'CoopJoin'.default.WaitMods.Length = 0;
	class'CoopJoin'.default.WaitDiffs.Length = 0;
	class'CoopLink'.default.MissionSlots.Length = 0;
	class'CoopLink'.default.bMissionRunning = false;
	class'CoopLink'.default.bMissionHistorySent = false;
	class'CoopLink'.default.bReopenPending = false;
	class'CoopLink'.default.bReturnPending = false;
	class'CoopLink'.default.bReopenAfterReturn = false;
	class'CoopLink'.default.bCampaignWait = false;
	class'CoopLink'.default.bJoinSendPending = false;
	class'CoopLink'.default.TestHoldJoinSends = 0;
	class'CoopLink'.default.WaitForGuestsSeconds = 120;
	class'CoopDropWait'.static.Reset();
	HeartbeatIdle();
}

// No partner heard and nothing announced, with the ini's settings: a beat every 2 s, a partner gone after 25 s of
// silence, movies bound at 240 s, loads at 300 s, applies at 120 s.
static function HeartbeatIdle()
{
	class'CoopHeartbeat'.default.BeatSeconds = 2;
	class'CoopHeartbeat'.default.SilenceSeconds = 25;
	class'CoopHeartbeat'.default.CutsceneSeconds = 240;
	class'CoopHeartbeat'.default.LoadingSeconds = 300;
	class'CoopHeartbeat'.default.ApplyingSeconds = 120;
	class'CoopHeartbeat'.default.SendingSeconds = 120;
	class'CoopTacticalNet'.default.AnnouncedKinds.Length = 0;
	class'CoopTacticalNet'.default.bWrote = false;
	class'CoopTacticalNet'.default.AnnouncedAt = 0;
	class'CoopHeartbeat'.default.ApplyAnnouncePieces = 16384;
	class'CoopHeartbeat'.default.MyPhase = class'CoopHeartbeat'.const.PHASE_NONE;
	class'CoopHeartbeat'.default.SentAt = 0;
	class'CoopHeartbeat'.default.TickAt = 0;
	class'CoopHeartbeat'.default.CoverPhase = 0;
	class'CoopHeartbeat'.default.CoverAt = 0;
	class'CoopHeartbeat'.default.bSendHeld = false;
	class'CoopHeartbeat'.default.Slots.Length = 0;
	class'CoopHeartbeat'.default.HeardAt.Length = 0;
	class'CoopHeartbeat'.default.Phases.Length = 0;
	class'CoopHeartbeat'.default.PhaseAt.Length = 0;
	class'CoopHeartbeat'.default.Numbers.Length = 0;
	class'CoopHeartbeat'.default.DeafSeconds = 10;
	class'CoopHeartbeat'.default.Unheard.Length = 0;
	class'CoopHeartbeat'.default.UnheardAt.Length = 0;
	class'CoopHeartbeat'.default.DeafFrom = 0;
	class'CoopHeartbeat'.default.IgnoreFrom = 0;
}

// A guest of the host "Ann", connected as player 1, nothing heard from the host yet.
static function GuestWithSlot()
{
	HeartbeatIdle();
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopLink'.default.HostPort = 0;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bTearDownPending = false;
	class'CoopLink'.default.DropReason = "";
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
}

// This game's last tick and last beat came Seconds earlier: its game was blocked since then
static function AgeOwnGame(int Seconds)
{
	class'CoopHeartbeat'.default.TickAt = class'CoopDropWait'.static.Clock() - Seconds;
	class'CoopHeartbeat'.default.SentAt = class'CoopDropWait'.static.Clock() - Seconds;
}

// Player Slot's "CoopBeat"(slot, phase), as its partner receives it
static function Beat(int Slot, int Phase)
{
	local CoopHeartbeat Listener;

	Listener = new class'CoopHeartbeat';
	Listener.OnRemoteCommand("CoopBeat", IntParams(Ints(Slot, Phase)));
}

// The host's "CoopBeat" with no phase, reporting the last beat it heard from each guest (HeardList: "slot:number,...")
static function HostBeatHeard(string HeardList)
{
	local CoopHeartbeat Listener;
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopHeartbeat'.const.PHASE_NONE, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(100, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(HeardList, Params);
	Listener = new class'CoopHeartbeat';
	Listener.OnRemoteCommand("CoopBeat", Params);
}

// The slot and phase of a "CoopBeat" read as ints (its number and the host's report follow)
static function array<int> SlotAndPhase(array<int> BeatInts)
{
	BeatInts.Length = Min(BeatInts.Length, 2);
	return BeatInts;
}

// This game's beat Number left Seconds earlier and the host has not reported it as heard yet
static function UnheardBeat(int Number, int Seconds)
{
	class'CoopHeartbeat'.default.Unheard.AddItem(Number);
	class'CoopHeartbeat'.default.UnheardAt.AddItem(class'CoopDropWait'.static.Clock() - Seconds);
}

// Player Slot's last beat, and the start of the phase it announced, came Seconds earlier
static function AgeBeat(int Slot, int Seconds)
{
	local int i;

	i = class'CoopHeartbeat'.default.Slots.Find(Slot);
	class'CoopHeartbeat'.default.HeardAt[i] -= Seconds;
	class'CoopHeartbeat'.default.PhaseAt[i] -= Seconds;
}

// The host on the Avenger with players 1 and 2 connected (join nonces 11 and 12), each heard just now. A roll call
// gives the guests RollCallSeconds 5, and a loading guest RollCallLoadSeconds 30.
function HostWithTwoGuests()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopJoin Join;

	HostRuleset();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	class'CoopRole'.default.RollCallSeconds = 5;
	class'CoopRole'.default.RollCallLoadSeconds = 30;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 3;
	Submit(Frame);
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 12);
	Hello(12, 2);
}

// Guest Slot's "CoopHere" to the roll call running
static function AnswerRollCall(int Slot)
{
	class'CoopRole'.static.OnHere(IntParams(Ints(class'CoopRole'.default.RollToken, Slot)));
}

// The roll call's time is up at the host's next tick, in place of waiting RollCallSeconds
static function RollCallTimeUp()
{
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
}

// A guest's "CoopHello"(nonce, wanted slot, player name), as the host receives it; a hello with no name is an older
// guest's
static function Hello(int Nonce, int Want, optional string PlayerName)
{
	local CoopJoin Join;
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Nonce, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Want, Params);
	if (PlayerName != "")
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(PlayerName, Params);
	}
	Join = new class'CoopJoin';
	Join.OnRemoteCommand("CoopHello", Params);
}

// The engine accepts a connection; a game with join nonce Nonce logs in on it and sends its nonce as a sync point
// (Nonce 0: nothing comes in on it).
function Connect(CoopJoin Join, int Nonce)
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx;

	NetMgr = `XCOMNETMANAGER;
	Idx = NetMgr.Connections.Length;
	NetMgr.Connections.Add(1);
	Join.OnAcceptedConnection(Idx);
	if (Nonce != 0)
	{
		NetMgr.Connections[Idx].ConnectedPlayerName = "Meowster's Kitten :3";
		NetMgr.ReceiveSyncPoint(Idx, IntParam(Nonce));
	}
}

// The engine closes connection Idx: the connection delegates, then its entry leaves the list.
function EngineCloses(int Idx)
{
	local XComGameStateNetworkManager NetMgr;
	local delegate<XComGameStateNetworkManager.OnNotifyConnectionClosed> Closed;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.NotifyConnectionClosedDelegates.Length; i++)
	{
		Closed = NetMgr.NotifyConnectionClosedDelegates[i];
		Closed(Idx);
	}
	NetMgr.Connections.Remove(Idx, 1);
}

// The host on the Avenger: no guest's batch merged in this process, no save written yet, no guest connected, the
// baton at rest, an Avenger autosave at most every 60 s
static function HostAutosaveIdle()
{
	class'CoopAutosaveMgr'.default.AvengerAutosaveSeconds = 60;
	class'CoopAutosaveMgr'.default.GuestMerges = 0;
	class'CoopAutosaveMgr'.default.SavedMerges = 0;
	class'CoopAutosaveMgr'.default.SavingMerges = 0;
	class'CoopAutosaveMgr'.default.AutosavedAt = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSession'.default.bRequestSent = false;
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.default.bGrantAfterFlush = false;
	class'CoopSession'.default.GrantUnacked = 0;
}

// A guest got a slot from Host and then reached its campaign on Day
static function JoinHost(out array<CoopGuestMemory.RecentHost> List, string Host, int Slot, string HostName, string Day)
{
	class'CoopGuestMemory'.static.NoteSlot(List, Host, 7778, false, Slot);
	class'CoopGuestMemory'.static.NoteJoined(List, Host, 7778, HostName, Day);
}

static function XComGameState NewFrame()
{
	return class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("script test");
}

static function Submit(XComGameState Frame)
{
	`XCOMHISTORY.AddGameStateToHistory(Frame);
}

// Sets bInPlay in the default object of StateClass, for a template test that creates objects of that class
// (CoopTemplateTests). Script holds the defaults of a native class as const, so the default object is looked up by
// its path.
static function StartInPlay(class<XComGameState_BaseObject> StateClass)
{
	XComGameState_BaseObject(FindObject(PathName(StateClass.Outer) $ ".Default__" $ StateClass.Name, StateClass)).bInPlay = true;
}

static function XComGameState_Objective AddObjective(XComGameState Frame, EObjectiveState ObjState)
{
	local XComGameState_Objective Objective;

	Objective = XComGameState_Objective(Frame.CreateNewStateObject(class'XComGameState_Objective'));
	Objective.ObjState = ObjState;
	return Objective;
}

// A unit with a character template of its own: a unit without one looks it up in the character template manager
// (IsSoldier), which a commandlet does not have
static function XComGameState_Unit AddUnit(XComGameState Frame, int Owner)
{
	local X2CharacterTemplate Template;
	local XComGameState_Unit Unit;

	Template = new class'X2CharacterTemplate';
	Template.SetTemplateName('CoopTestUnit');
	Unit = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit', Template));
	if (Owner != class'CoopOwnership'.const.NO_OWNER)
	{
		class'CoopOwnership'.static.SetOwner(Unit, Owner);
	}
	return Unit;
}

// A rookie of player Owner named "<First> Lee" with 5 HP, of the game's soldier template (a template test: a unit
// copied into a start state looks its template up by name)
static function XComGameState_Unit AddSoldier(XComGameState Frame, int Owner, string First)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('Soldier')));
	class'CoopOwnership'.static.SetOwner(Unit, Owner);
	Unit.SetUnitName(First, "Lee", "");
	Unit.SetBaseMaxStat(eStat_HP, 5);
	Unit.SetCurrentStat(eStat_HP, 5);
	return Unit;
}

// The history index of the newest frame
static function int LastFrame()
{
	return `XCOMHISTORY.GetCurrentHistoryIndex();
}

// A unit of the frame's, changed in it
static function XComGameState_Unit ChangeUnit(XComGameState Frame, XComGameState_Unit Unit)
{
	return XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
}

// The owner of unit UnitID in the newest frame
static function int OwnerNow(int UnitID)
{
	return class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)));
}

// The co-op campaign with squad slot 0 the host's and slot 1 the first guest's, and XComHQ with a squad of two empty
// slots
static function XComGameState_HeadquartersXCom AddSquadCampaign(XComGameState Frame)
{
	local XComGameState_CoopCampaign Coop;
	local XComGameState_HeadquartersXCom XComHQ;
	local StateObjectReference Empty;

	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.SquadSlotOwner.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Coop.SquadSlotOwner.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	XComHQ.Squad.AddItem(Empty);
	XComHQ.Squad.AddItem(Empty);
	return XComHQ;
}

// The pending frame of a squad change: Unit goes into squad slot Index
static function XComGameState PlaceInSquad(XComGameState_HeadquartersXCom XComHQ, int Index, XComGameState_Unit Unit)
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom NewHQ;

	Frame = NewFrame();
	NewHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	NewHQ.Squad[Index] = Unit.GetReference();
	return Frame;
}

static function int SquadSlotUnit(XComGameState Frame, int Index)
{
	local XComGameState_HeadquartersXCom XComHQ;

	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersXCom', XComHQ)
	{
		return XComHQ.Squad[Index].ObjectID;
	}
	return -1;
}

static function XComGameStateNetworkManager.PendingGameData Piece(int OrderIndex, int BunchOffset, optional ePendingDataState PendingState)
{
	local XComGameStateNetworkManager.PendingGameData Data;

	Data.OrderIndex = OrderIndex;
	Data.BunchOffset = BunchOffset;
	Data.PendingState = PendingState;
	return Data;
}

static function array<int> OrderIndices(const out array<XComGameStateNetworkManager.PendingGameData> Pieces)
{
	local array<int> Indices;
	local int i;

	for (i = 0; i < Pieces.Length; i++)
	{
		Indices.AddItem(Pieces[i].OrderIndex);
	}
	return Indices;
}

// A level named LevelName at Offset on Machine, keyed as CoopTacticalKismet.Collect keys a streamed level: its
// Main_Sequence
static function Sequence AddKismetLevel(Sequence Machine, string LevelName, vector Offset, out array<Object> Levels,
	out array<string> Keys)
{
	local Sequence Level;

	Level = new(Machine, LevelName) class'Sequence';
	Levels.AddItem(Level);
	Keys.AddItem(class'CoopTacticalKismet'.static.LevelKey(Level.Name, Offset));
	return new(Level, "Main_Sequence") class'Sequence';
}

static function SeqVar_Int AddKismetInt(Sequence Main, string VariableName, int Value, out array<SequenceObject> Objects)
{
	local SeqVar_Int Variable;

	Variable = new(Main, VariableName) class'SeqVar_Int';
	Variable.IntValue = Value;
	Objects.AddItem(Variable);
	return Variable;
}

// Machine A's kismet objects sent to machine B and applied there, as CoopTacticalKismet.Send and Apply carry them
static function CoopTacticalKismet.KismetMatch SendKismet(array<SequenceObject> ObjectsA, array<Object> LevelsA,
	array<string> KeysA, array<SequenceObject> ObjectsB, array<Object> LevelsB, array<string> KeysB)
{
	return class'CoopTacticalKismet'.static.Match(class'CoopTacticalKismet'.static.KeyObjects(ObjectsB, LevelsB, KeysB),
		class'CoopTacticalKismet'.static.Pack(class'CoopTacticalKismet'.static.KeyObjects(ObjectsA, LevelsA, KeysA)));
}
