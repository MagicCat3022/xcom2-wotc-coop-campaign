//---------------------------------------------------------------------------------------
//  FILE:    CoopScriptTest.uc
//  PURPOSE: One script test (CoopScriptTestsCommandlet). Run() builds the campaign state it needs in the history
//           the commandlet made for it, calls the mod's code, and checks the result: the first expectation that
//           does not hold is the test's failure. Each test's header names its break: the change to the mod that
//           turns it red. The mod's static state (config defaults) lasts for the whole run, so a test sets every
//           default it reads.
//---------------------------------------------------------------------------------------
class CoopScriptTest extends Object abstract;

var string Failure;
var string SkipReason;
var array<string> Fixtures;     // "<folder relative to XComGame>|<name>|<fingerprint>", from the command line

function Run();

static function NewEngineState()
{
	local XComEditorEngine Engine;

	Engine = XComEditorEngine(class'Engine'.static.GetEngine());
	Engine.CreateGameStateHistory();
	Engine.EventManager = new class'X2EventManager';
	Engine.CardManager = new class'X2CardManager';
	Engine.GameStateNetworkManager = new class'XComGameStateNetworkManager';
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

static function array<int> Ints(int A, optional int B = -999, optional int C = -999)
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
	return Values;
}

static function XComGameState NewFrame()
{
	return class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("script test");
}

static function Submit(XComGameState Frame)
{
	`XCOMHISTORY.AddGameStateToHistory(Frame);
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
