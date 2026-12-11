// The Chosen's alert comes back while the Chosen has neither come nor been called (CoopListenerRepair.RepairListeners).
// On a mission with a Chosen's spawning tag, XComGameState_BattleData.OnBeginTacticalPlay registers the alert once, and
// a received history or a save can lose it: the Chosen then never comes. Once an alert called the Chosen (its spawn
// listener waits for the alien turn), or a Chosen unit is in the mission, a second alert brings a second Chosen.
// The Chosen's spawning tags and character template come from the game's templates, so this test runs with them
// (CoopTemplateTests).
// Break: RepairChosenAlert registers the alert while the spawn listener is registered, or with a Chosen unit in the
// mission; or RepairObjectListeners leaves the alert out.
class CoopTest_ChosenAlertRepaired extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData BattleData;
	local Object SourceObj;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_BattleData');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	XComHQ.TacticalGameplayTags.AddItem('Chosen_AssassinActive');
	BattleData = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Submit(Frame);
	SourceObj = BattleData;

	class'CoopListenerRepair'.static.RepairListeners("script test");
	Expect(`XEVENTMGR.IsRegistered(SourceObj, 'PlayerTurnEnded', ELD_OnStateSubmitted, BattleData.ActivateChosenAlert),
		"no alert after the repair on a mission whose Chosen has not come");

	`XEVENTMGR.UnRegisterFromAllEvents(SourceObj);
	`XEVENTMGR.RegisterForEvent(SourceObj, 'PlayerTurnBegun', BattleData.ActivatedChosenSpawnListener, ELD_OnStateSubmitted);
	class'CoopListenerRepair'.static.RepairListeners("script test");
	Expect(!`XEVENTMGR.IsRegistered(SourceObj, 'PlayerTurnEnded', ELD_OnStateSubmitted, BattleData.ActivateChosenAlert),
		"an alert after the repair while the Chosen's spawn listener waits for the alien turn");

	`XEVENTMGR.UnRegisterFromAllEvents(SourceObj);
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('ChosenAssassin'));
	Submit(Frame);
	class'CoopListenerRepair'.static.RepairListeners("script test");
	Expect(!`XEVENTMGR.IsRegistered(SourceObj, 'PlayerTurnEnded', ELD_OnStateSubmitted, BattleData.ActivateChosenAlert),
		"an alert after the repair with the Chosen in the mission");
}
