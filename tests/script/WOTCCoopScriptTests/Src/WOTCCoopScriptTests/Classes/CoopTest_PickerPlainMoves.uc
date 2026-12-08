// A watching player's open picker stays open through a partner's plain moves and closes for any other frame. A plain move
// is a StandardMove of an XCom soldier that no enemy interrupts; a shot, an interrupted or resumed move, an alien's move
// and a game rule frame are not; the game's count of a move (a change frame) is. FramesPlain names the first frame that is not.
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
	local int First, Shot;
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
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_None);
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_None);
	Expect(class'CoopSharedTurn'.static.FramesPlain(First, LastFrame(), Why), "two plain moves were judged not plain: " $ Why);

	AbilityFrame(Soldier, 'StandardShot', eInterruptionStatus_None);
	Shot = LastFrame();
	Expect(!class'CoopSharedTurn'.static.FramePlain(Shot, Why), "a shot was judged plain");
	ExpectText("what a shot is", Why, "StandardShot");

	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Interrupt);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "an interrupted move was judged plain");
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Resume);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "a resumed move was judged plain");

	AbilityFrame(Alien, 'StandardMove', eInterruptionStatus_None);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "an alien's move was judged plain");

	Frame = `XCOMHISTORY.CreateNewGameState(true, XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext()));
	Frame.ModifyStateObject(class'XComGameState_Player', XCom.ObjectID);
	Submit(Frame);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "a game rule frame was judged plain");

	// a range names the first frame that is not plain
	Expect(!class'CoopSharedTurn'.static.FramesPlain(First, LastFrame(), Why), "a range with a shot in it was judged plain");
	ExpectText("the first frame of the range that is not plain", Why, "frame " $ Shot $ ":");

	// the game's change frames: its count of a move is plain, any other is not
	ChangeFrame(Soldier, "Analytics Unit Moved");
	Expect(class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "the count of a move was judged not plain: " $ Why);
	ChangeFrame(Soldier, "Analytics Break Door");
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "a door's break was judged plain");
}

// a change frame of the game with Info as its text, holding a state of Unit
static function ChangeFrame(XComGameState_Unit Unit, string Info)
{
	local XComGameState Frame;

	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(Info);
	Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID);
	Submit(Frame);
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
