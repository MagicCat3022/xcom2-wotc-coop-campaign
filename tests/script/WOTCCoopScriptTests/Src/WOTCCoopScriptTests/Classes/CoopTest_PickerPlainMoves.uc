// A watching player's open picker stays open through a partner's plain moves and closes for any other frame. A plain move
// is a StandardMove of an XCom soldier that no enemy interrupts; a shot, an interrupted or resumed move, an alien's move
// and a game rule frame are not. FramesPlain names the first frame that is not.
// In the commandlet this test ends with the template managers' assert, so it runs with the game's templates
// (CoopTemplateTests).
// Break: FramePlain takes any ability, any team or any interruption status as plain, or loses the first frame it
// names (CoopSharedTurn.FramesPlain).
class CoopTest_PickerPlainMoves extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Soldier, Alien;
	local int First;
	local string Why;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Soldier.SetControllingPlayer(XCom.GetReference());
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Alien.SetControllingPlayer(Aliens.GetReference());
	Submit(Frame);

	First = LastFrame() + 1;
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_None);                    // First: plain
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_None);                    // First + 1: plain
	Expect(class'CoopSharedTurn'.static.FramesPlain(First, First + 1, Why), "two plain moves were judged not plain: " $ Why);

	AbilityFrame(Soldier, 'StandardShot', eInterruptionStatus_None);                    // First + 2: a shot
	Expect(!class'CoopSharedTurn'.static.FramePlain(First + 2, Why), "a shot was judged plain");
	ExpectText("what a shot is", Why, "StandardShot");

	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Interrupt);               // First + 3: interrupted
	Expect(!class'CoopSharedTurn'.static.FramePlain(First + 3, Why), "an interrupted move was judged plain");
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Resume);                  // First + 4: resumed
	Expect(!class'CoopSharedTurn'.static.FramePlain(First + 4, Why), "a resumed move was judged plain");

	AbilityFrame(Alien, 'StandardMove', eInterruptionStatus_None);                      // First + 5: an alien's move
	Expect(!class'CoopSharedTurn'.static.FramePlain(First + 5, Why), "an alien's move was judged plain");

	Frame = `XCOMHISTORY.CreateNewGameState(true, XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext()));
	Frame.ModifyStateObject(class'XComGameState_Player', XCom.ObjectID);
	Submit(Frame);                                                                      // First + 6: a game rule frame
	Expect(!class'CoopSharedTurn'.static.FramePlain(First + 6, Why), "a game rule frame was judged plain");

	// a range names the first frame that is not plain
	Expect(!class'CoopSharedTurn'.static.FramesPlain(First, First + 6, Why), "a range with a shot in it was judged plain");
	ExpectText("the first frame of the range that is not plain", Why, "frame " $ (First + 2) $ ":");
}

// a frame of the ability Ability by Unit, as the engine builds one (a state of the unit in its own context)
static function AbilityFrame(XComGameState_Unit Unit, name Ability, EInterruptionStatus Status)
{
	local XComGameStateContext_Ability Context;
	local XComGameState Frame;

	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.AbilityTemplateName = Ability;
	Context.InputContext.SourceObject = Unit.GetReference();
	Context.SetInterruptionStatus(Status);
	Frame = `XCOMHISTORY.CreateNewGameState(true, Context);
	Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID);
	Submit(Frame);
}
