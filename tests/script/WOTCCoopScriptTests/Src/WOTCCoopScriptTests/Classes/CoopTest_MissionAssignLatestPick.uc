// The host picks a player for a soldier in a mission, then another: the soldier goes to the last pick at the next XCOM
// turn's begin, not before, and the request is gone after it. A pick of the soldier's own player cancels its request.
// Break: CoopMissionAssign.Queue keeps the first pick, or a pick of the owner records a request.
class CoopTest_MissionAssignLatestPick extends CoopScriptTest;

function Run()
{
	local XComGameState_Unit Soldier, Other;
	local XComGameState Frame;

	AssignMission(Ints(1, 2), Soldier, Other);

	Expect(class'CoopMissionAssign'.static.Queue(Soldier.ObjectID, 1), "the pick of player 1 was refused");
	Expect(class'CoopMissionAssign'.static.Queue(Soldier.ObjectID, 2), "the pick of player 2 was refused");
	ExpectInt("the soldier's request", class'CoopMissionAssign'.static.PendingOwner(Soldier.ObjectID), 2);
	ExpectInt("the soldier's owner before the turn", OwnerNow(Soldier.ObjectID), class'XComGameState_CoopCampaign'.const.SLOT_HOST);

	Expect(class'CoopMissionAssign'.static.Queue(Other.ObjectID, 1), "the pick of player 1 for the other soldier was refused");
	Expect(class'CoopMissionAssign'.static.Queue(Other.ObjectID, class'XComGameState_CoopCampaign'.const.SLOT_HOST),
		"the host's pick of its own soldier did not cancel the request");
	ExpectInt("the other soldier's request", class'CoopMissionAssign'.static.PendingOwner(Other.ObjectID), class'CoopOwnership'.const.NO_OWNER);

	// the frame stays pending: in the commandlet, a frame with a changed unit goes into the history with the template
	// managers' assert (OnPlayerTurnBegun submits it in the game)
	Frame = NewFrame();
	ExpectInt("soldiers given at the turn's begin", class'CoopMissionAssign'.static.Apply(Frame), 1);
	ExpectInt("the soldier's owner in the turn's frame",
		class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(Frame.GetGameStateForObjectID(Soldier.ObjectID))), 2);
	Expect(Frame.GetGameStateForObjectID(Other.ObjectID) == none, "the turn's frame changed the other soldier");
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectInt("the soldier's request after the turn", class'CoopMissionAssign'.static.PendingOwner(Soldier.ObjectID), class'CoopOwnership'.const.NO_OWNER);
	EndAssignMission();
}

// The host in a shared-turn mission with the guests Watching connected and watching it, and two soldiers of its own.
static function AssignMission(array<int> Watching, out XComGameState_Unit Soldier, out XComGameState_Unit Other)
{
	local WorldInfo WI;
	local CoopTestMissionGame Game;
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Player XCom;
	local CoopTacticalRuleset Rules;

	TestNet();
	SharedTurnHost(Watching);
	WI = class'WorldInfo'.static.GetWorldInfo();
	Game = WI.Spawn(class'CoopTestMissionGame');
	WI.Game = Game;
	Rules = WI.Spawn(class'CoopTacticalRuleset');
	Game.UseRules(Rules);
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = Watching.Length + 1;
	Coop.TurnMode = class'XComGameState_CoopCampaign'.const.TURNS_SHARED;
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Soldier = AddXComSoldier(Frame, XCom, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Other = AddXComSoldier(Frame, XCom, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Submit(Frame);
}

// A living soldier of the XCom player, owned by Owner: a template of its own, as AddUnit makes one. The template becomes
// a soldier's after the unit's creation: XComGameState_Unit.OnCreation gives a soldier its default class through the
// soldier class template manager, which a commandlet does not have.
static function XComGameState_Unit AddXComSoldier(XComGameState Frame, XComGameState_Player XCom, int Owner)
{
	local X2CharacterTemplate Template;
	local XComGameState_Unit Unit;

	Template = new class'X2CharacterTemplate';
	Template.SetTemplateName('CoopTestSoldier');
	Unit = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit', Template));
	Template.bIsSoldier = true;
	Unit.SetControllingPlayer(XCom.GetReference());
	Unit.SetBaseMaxStat(eStat_HP, 5);
	Unit.SetCurrentStat(eStat_HP, 5);
	class'CoopOwnership'.static.SetOwner(Unit, Owner);
	return Unit;
}

// The map's requests end with the test, as with a map change
static function EndAssignMission()
{
	local CoopMissionAssign Assign;

	Assign = class'CoopMissionAssign'.static.Holder();
	if (Assign != none)
	{
		Assign.Destroy();
	}
	class'CoopLink'.default.bMissionRunning = false;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
