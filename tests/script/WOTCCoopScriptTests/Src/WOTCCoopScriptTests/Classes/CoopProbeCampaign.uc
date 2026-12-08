//---------------------------------------------------------------------------------------
//  FILE:    CoopProbeCampaign.uc
//  PURPOSE: The campaign of the edit-authority probes (CoopTest_Probe*, template tests; design v2 of 2026-12-07): XComHQ
//           with a stack of the game's Supplies item and one soldier of the host, Ann, with 5 HP. Built alike in two
//           histories it hands out the same ObjectIDs, so one test can play the host's history and then a guest's.
//---------------------------------------------------------------------------------------
class CoopProbeCampaign extends CoopScriptTest abstract;

static function XComGameState_Unit Build(int Supplies)
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Item;
	local XComGameState_Unit Ann;

	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Item');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_Objective');
	StartInPlay(class'XComGameState_HeadquartersProjectResearch');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Item = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate('Supplies').CreateInstanceFromTemplate(Frame);
	Item.Quantity = Supplies;
	XComHQ.AddItemToHQInventory(Item);
	Ann = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Ann");
	Submit(Frame);
	return Ann;
}

// The research start of XComGameState_HeadquartersXCom.SetNewResearchProject without a tech: a new project on
// XComHQ.Projects, paid with Cost supplies (the game's own function submits at once and plays a narrative)
static function int StartResearch(XComGameState Frame, int Cost)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersProjectResearch Project;

	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', HQ().ObjectID));
	Project = XComGameState_HeadquartersProjectResearch(Frame.CreateNewStateObject(class'XComGameState_HeadquartersProjectResearch'));
	XComHQ.Projects.AddItem(Project.GetReference());
	XComHQ.AddResource(Frame, 'Supplies', -Cost);
	return Project.ObjectID;
}

static function XComGameState_HeadquartersXCom HQ()
{
	return XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
}

static function int HP(XComGameState_Unit Unit)
{
	return int(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID)).GetCurrentStat(eStat_HP));
}

// The research projects a class iteration of the history finds
static function int ResearchProjects()
{
	local XComGameState_HeadquartersProjectResearch Project;
	local int Count;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_HeadquartersProjectResearch', Project)
	{
		Count++;
	}
	return Count;
}

static function string ClassOf(int ObjectID)
{
	local XComGameState_BaseObject StateObject;

	StateObject = `XCOMHISTORY.GetGameStateForObjectID(ObjectID);
	return StateObject != none ? string(StateObject.Class.Name) : "none";
}

// A guest's history in place of the host's: the engine gets a new history, the templates stay
static function NewHistory()
{
	XComEditorEngine(class'Engine'.static.GetEngine()).CreateGameStateHistory();
}

// The bytes of the newest frame, as a merge state carries the batch frame (CoopSession.FlushBatch)
static function array<byte> NewestFrameBytes()
{
	local array<byte> Bytes;

	class'XComGameState'.static.WriteToByteArray(`XCOMHISTORY.GetGameStateFromHistory(-1), Bytes);
	return Bytes;
}
