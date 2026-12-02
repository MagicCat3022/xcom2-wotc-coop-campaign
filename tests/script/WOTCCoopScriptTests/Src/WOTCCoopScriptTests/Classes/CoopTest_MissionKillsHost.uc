// The host counts each squad soldier's kills in the mission for the guests' mission summary and sends them with the
// result (CoopMissionReport.BuildFrom; the guest's Receive reads them): the soldier's kills since its map's start
// state. The next map of a multi-part mission (XComPlayerController.TransferToNewMission) has a start state of its
// own, and the history archives the frames before each start state, so the soldiers keep their count from the
// mission's start over the transfer (CarryKillsOverFrom). Ann had 2 kills before the mission, gets 1 on the first map
// and 1 on the second; Bo gets 1 on the second map only; Cy joins after the second map's start, so its kills are not
// known. A script test cannot add a start state (the editor crashes; CoopTemplateTests), so plain frames stand for the
// two maps' start states. Runs with the game's templates (CoopTemplateTests): in a commandlet, the BeginTacticalPlay
// calls of the new objects ended the process at a template manager lookup.
// Break: BuildFrom sends the career kills (Ann reads 3 after the first map), CarryKillsOverFrom keeps nothing (Ann
// reads 1 after the second map), or KillsAtMissionStart counts a soldier that came later from zero (Cy reads 1).
class CoopTest_MissionKillsHost extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local XComGameState_Unit Ann, Bo, Cy;
	local StateObjectReference Gone;
	local int MapStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_BattleData');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddUnit(Frame, 1);
	Ann.SimGetKill(Gone);
	Ann.SimGetKill(Gone);
	Bo = AddUnit(Frame, 1);
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Bo.GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Battle.bLocalPlayerWon = true;
	Submit(Frame);
	MapStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SimGetKill(Gone);
	Submit(Frame);
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(MapStart));
	ExpectInt("Ann's kills in the mission on its first map", class'CoopMissionReport'.static.MissionKillsFor(Ann.ObjectID, Battle.ObjectID), 1);
	ExpectInt("Bo's kills in the mission on its first map", class'CoopMissionReport'.static.MissionKillsFor(Bo.ObjectID, Battle.ObjectID), 0);

	// the next map's start state brings the squad and the mission's BattleData
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	ChangeUnit(Frame, Ann);
	ChangeUnit(Frame, Bo);
	Frame.ModifyStateObject(class'XComGameState_BattleData', Battle.ObjectID);
	class'CoopMissionReport'.static.CarryKillsOverFrom(Frame, MapStart);
	Submit(Frame);
	MapStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SimGetKill(Gone);
	ChangeUnit(Frame, Bo).SimGetKill(Gone);
	Cy = AddUnit(Frame, 1);
	Cy.SimGetKill(Gone);
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.Squad.AddItem(Cy.GetReference());
	Submit(Frame);
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(MapStart));
	ExpectInt("Ann's kills in the mission after its second map", class'CoopMissionReport'.static.MissionKillsFor(Ann.ObjectID, Battle.ObjectID), 2);
	ExpectInt("Bo's kills in the mission after its second map", class'CoopMissionReport'.static.MissionKillsFor(Bo.ObjectID, Battle.ObjectID), 1);
	ExpectInt("the kills in the mission of a soldier that came after its map's start", class'CoopMissionReport'.static.MissionKillsFor(Cy.ObjectID, Battle.ObjectID), -1);
}
