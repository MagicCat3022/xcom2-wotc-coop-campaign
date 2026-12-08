//---------------------------------------------------------------------------------------
//  FILE:    CoopOptimismFixture.uc
//  PURPOSE: The campaign of the optimistic squad edit tests (CoopOptimism, edit authority design v2 stage 1), played by
//           the host and then by the guest of player 1, Bob's player. The squad edit campaign (CoopSquadEditFixture) is
//           built alike in two histories, so it hands out the same ObjectIDs: the host's frames come first, and the
//           newest is the host's batch (TakeBatch); then the guest's history (GuestSide) gets the batch the way a guest
//           does: "CoopAlign" with the batch's frame, the host's fingerprint and the orders it settles, the history padded
//           to that frame as CoopSession.AlignHistory pads it (a script test has no Avenger), and the merge state
//           through the engine's receive function and CoopSession.OnReceiveMergeGameState. The guest is connected, so a
//           fingerprint that differs after the merge sends "CoopResyncRequest". The rookies are XComHQ's crew here: the
//           fingerprint covers the items they carry.
//---------------------------------------------------------------------------------------
class CoopOptimismFixture extends CoopSquadEditFixture abstract;

const SEED = 1234;    // the random seeds of both sides' campaign (Build)

var CoopTestNet Net;
var CoopSession Session;
var CoopSquadEdit Listener;
var int BobRifle, AnnRifle, CidRifle;   // each rookie's rifle in the campaign as built
var array<byte> HostBatch;
var string HostFp;
var int HostFrame;

// The squad edit campaign, its rookies in XComHQ's crew (a frame of its own). The random seeds are the same on both
// sides: a rookie's will is rolled when it is created.
function Build()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	class'Engine'.static.GetEngine().SetRandomSeeds(SEED);
	super.Build();
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	XComHQ.AddToCrewNoStrategy(Ann);
	XComHQ.AddToCrewNoStrategy(Bob);
	XComHQ.AddToCrewNoStrategy(Cid);
	Submit(Frame);
}

// The host's history: the campaign as built, the host's players named
function HostSide()
{
	Net = TestNet();
	Build();
	ClearQueue();
	BobRifle = PrimaryOf(Bob);
	AnnRifle = PrimaryOf(Ann);
	CidRifle = PrimaryOf(Cid);
	class'CoopRoster'.default.PlayerNames.Length = 3;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerNames[2] = "Cid";
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.BatchSettles.Length = 0;
	class'CoopSession'.default.LastBatchFrame = 0;
}

// The host's own change: Unit's primary weapon becomes inventory item ItemID, as the host's loadout screen makes it
static function HostEquip(XComGameState_Unit Unit, int ItemID)
{
	Submit(LoadoutEquipFrame(Unit, ItemID));
}

// The newest host frame is the host's batch: its bytes, the host's fingerprint and its frame
function TakeBatch()
{
	HostBatch = class'CoopProbeCampaign'.static.NewestFrameBytes();
	HostFp = class'CoopSession'.static.Fingerprint();
	HostFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
}

// The guest's history: the same campaign in a new history, as player 1, connected, with nothing pending and no merge yet
function GuestSide()
{
	class'CoopProbeCampaign'.static.NewHistory();
	Build();
	class'CoopRole'.default.LocalSlotOverride = 1;
	Net.bClientConnection = true;
	Net.Sent.Length = 0;
	class'CoopSquadEdit'.default.NextSeq = 0;
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_NONE;
	class'CoopOptimism'.static.Reset("a new test");
	class'CoopOptimism'.default.Rollbacks = 0;
	class'CoopOptimism'.default.Reapplied = 0;
	class'CoopOptimism'.default.Undone = 0;
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bApplyingRemote = false;
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.default.bPassOnGrant = false;
	class'CoopSession'.default.PendingBatch = 0;
	class'CoopSession'.default.AppliedBatch = `XCOMHISTORY.GetCurrentHistoryIndex();
	class'CoopSession'.default.LastHandledFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
	class'CoopResync'.default.bAsked = false;
	class'CoopResync'.default.bLoading = false;
	class'CoopResync'.default.bGaveUp = false;
	class'CoopResync'.default.Attempts = 0;
	class'CoopRoster'.default.Toasts.Length = 0;
	Session = new class'CoopSession';
	Listener = new class'CoopSquadEdit';
}

// The guest's click in Bob's loadout: his primary weapon becomes inventory item ItemID. The frame goes through the
// ruleset's path (CoopSquadEdit.Order): into the history as the guest's own frame, or out in the gap. The order's
// sequence.
function int Click(int ItemID)
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;

	Edit = PrimaryEdit(1, Bob, ItemID, PrimaryOf(Bob));
	Frame = LoadoutEquipFrame(Bob, ItemID);
	if (class'CoopSquadEdit'.static.Order(Edit) == class'CoopSquadEdit'.const.FRAME_RELAY)
	{
		Submit(Frame);
	}
	else
	{
		`XCOMHISTORY.CleanupPendingGameState(Frame);
	}
	return Edit.Seq;
}

// The host's batch announced: "CoopAlign" with its frame, the host's fingerprint and the orders it settles (player and
// sequence pairs); then the history padded to the batch's frame
function Align(array<int> Settles)
{
	local array<byte> Params;
	local int Value;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(HostFrame, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(HostFp, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Settles.Length / 2, Params);
	foreach Settles(Value)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
	}
	Session.OnRemoteCommand("CoopAlign", Params);
	class'CoopSession'.default.bApplyingRemote = true;
	while (`XCOMHISTORY.GetCurrentHistoryIndex() < HostFrame)
	{
		Submit(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: align history"));
	}
	class'CoopSession'.default.bApplyingRemote = false;
}

// The host's batch lands: the merge state, then the guest's handling of it
function Merge()
{
	Net.ReceiveMergeGameState(HostBatch, `XCOMHISTORY.GetCurrentHistoryIndex());
	Session.OnReceiveMergeGameState(`XCOMHISTORY.GetGameStateFromHistory(-1));
}

// The host's answer to order Seq: a refusal (Why, the player Who took the item, the host's batch frame Frame)
function Refusal(int Seq, int Why, int Who, int Frame)
{
	Listener.OnRemoteCommand("CoopSquadEditRefused", IntParams(Ints(1, Seq, Why, Who, Frame)));
}

static function name TemplateOf(int ItemID)
{
	local XComGameState_Item Item;

	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(ItemID));
	return Item != none ? Item.GetMyTemplateName() : '';
}
