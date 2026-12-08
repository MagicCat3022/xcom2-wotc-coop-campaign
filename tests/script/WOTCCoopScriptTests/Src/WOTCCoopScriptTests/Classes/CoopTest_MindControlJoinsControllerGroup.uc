// A soldier a Sectoid mind-controls in a co-op mission leaves the XCom group for the Sectoid's pod, as in single player
// (X2EventListener_CoopCampaign.JoinControllerGroup makes the move CHL makes only in single player), and the control's
// end puts the soldier back in the XCom group. In single player CHL has moved the soldier already and the listener
// moves nothing.
// In the commandlet this test ends with the template managers' assert (AddUnitToGroup in a later frame), so it runs
// with the game's templates (CoopTemplateTests).
// Break: JoinControllerGroup moves nothing, or moves the unit in single player too.
class CoopTest_MindControlJoinsControllerGroup extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Soldier, Sectoid;
	local XComGameState_AIGroup XComGroup, Pod;
	local XComGameState_AIPlayerData AIData;
	local X2Effect_MindControl Effect;
	local array<int> NoUnits;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_AIGroup');
	StartInPlay(class'XComGameState_AIPlayerData');
	StartInPlay(class'XComGameState_CoopCampaign');
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_CoopCampaign');
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Soldier.SetControllingPlayer(XCom.GetReference());
	Sectoid = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Sectoid.SetControllingPlayer(Aliens.GetReference());
	XComGroup = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, Soldier);
	Pod = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_Alien, Sectoid);
	AIData = XComGameState_AIPlayerData(Frame.CreateNewStateObject(class'XComGameState_AIPlayerData'));
	AIData.Init(Aliens.ObjectID, Frame);
	Submit(Frame);

	Expect(!MindControl(Soldier, Sectoid, Aliens, true), "the listener moved a unit in single player");
	ExpectInts("the XCom group in single player", Members(XComGroup), Ints(Soldier.ObjectID));
	ExpectInts("the pod in single player", Members(Pod), Ints(Sectoid.ObjectID));

	Expect(MindControl(Soldier, Sectoid, Aliens, false), "the listener moved nothing in a co-op mission");
	ExpectInts("the XCom group", Members(XComGroup), NoUnits);
	ExpectInts("the pod", Members(Pod), Ints(Sectoid.ObjectID, Soldier.ObjectID));

	// the control's end (X2Effect_MindControl.OnEffectRemoved): the soldier back to the XCom player, and the AI data
	// update CHL makes in every game
	Frame = NewFrame();
	Soldier = ChangeUnit(Frame, Soldier);
	Soldier.SetControllingPlayer(XCom.GetReference());
	Effect = new class'X2Effect_MindControl';
	Effect.UpdateAIData(Frame, Soldier, false);
	Submit(Frame);
	ExpectInts("the XCom group after the control", Members(XComGroup), Ints(Soldier.ObjectID));
	ExpectInts("the pod after the control", Members(Pod), Ints(Sectoid.ObjectID));
}

// The frame of Controller's mind control of Unit (X2Effect_MindControl.OnEffectAdded): Unit goes to Controller's
// player, and the listener runs as in a game that is single player or not. Whether the listener moved Unit.
static function bool MindControl(XComGameState_Unit Unit, XComGameState_Unit Controller, XComGameState_Player Player, bool bSinglePlayer)
{
	local XComGameStateContext_Ability Context;
	local XComGameState Frame;
	local XComGameState_Unit Controlled;
	local bool bMoved;

	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject = Controller.GetReference();
	Context.InputContext.PrimaryTarget = Unit.GetReference();
	Frame = `XCOMHISTORY.CreateNewGameState(true, Context);
	Controlled = ChangeUnit(Frame, Unit);
	Controlled.SetControllingPlayer(Player.GetReference());
	bMoved = class'X2EventListener_CoopCampaign'.static.JoinControllerGroup(Frame, Controlled, bSinglePlayer);
	Submit(Frame);
	return bMoved;
}

static function array<int> Members(XComGameState_AIGroup Group)
{
	local XComGameState_AIGroup Now;
	local StateObjectReference Member;
	local array<int> IDs;

	Now = XComGameState_AIGroup(`XCOMHISTORY.GetGameStateForObjectID(Group.ObjectID));
	foreach Now.m_arrMembers(Member)
	{
		IDs.AddItem(Member.ObjectID);
	}
	return IDs;
}
