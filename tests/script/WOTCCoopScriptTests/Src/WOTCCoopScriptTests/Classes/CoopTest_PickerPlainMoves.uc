// A watching player's open picker stays open through a partner's plain moves and closes for any other frame. A plain move
// is a StandardMove of an XCom soldier, interrupted or not; a shot, an alien's move and a game rule frame are not; the
// game's count of a move and an enemy's knowledge of a unit (change frames) are. A move an enemy's knowledge interrupted
// is plain as a whole; one an overwatch shot interrupted is not, and the shot is what FramesPlain names. FramesPlain
// names the first frame that is not plain.
// A kismet frame is plain when its op shows nothing: the map's answer to a soldier's sight (SeqEvent_UnitSawObject, then
// SeqCond_CompareUnit) is, an op that plays a voice is not, and so is an op this machine does not hold.
// In the commandlet this test ends with the template managers' assert, so it runs with the game's templates
// (CoopTemplateTests).
// Break: FramePlain takes any ability or any team as plain, takes an interrupted or resumed move as not plain, takes an
// enemy's knowledge as not plain or any change frame as plain, or loses the first frame it names
// (CoopSharedTurn.FramesPlain); OpsShowNothing takes an op that builds a visualization, or no op, as plain, or
// KismetOpName keeps the summary's head or reads a missing op as a name.
class CoopTest_PickerPlainMoves extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Soldier, Alien;
	local int First, Shot, Interrupted, Overwatch;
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

	// an interrupted move: the interrupted frame, what interrupted it, the resumed frame. An alerted enemy's knowledge
	// of the soldier at that tile shows nothing (XComGameState_Unit.UpdateAlertData); an overwatch shot does
	Interrupted = LastFrame() + 1;
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Interrupt);
	ChangeFrame(Alien, "UpdateAlertData [" $ Alien.ObjectID @ "eAC_SeesSpottedUnit" @ Soldier.ObjectID $ "]");
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Resume);
	ChangeFrame(Soldier, "Analytics Unit Moved");
	Expect(class'CoopSharedTurn'.static.FramesPlain(Interrupted, LastFrame(), Why),
		"a move an enemy's knowledge interrupted was judged not plain: " $ Why);
	Interrupted = LastFrame() + 1;
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Interrupt);
	AbilityFrame(Alien, 'OverwatchShot', eInterruptionStatus_None);
	Overwatch = LastFrame();
	AbilityFrame(Soldier, 'StandardMove', eInterruptionStatus_Resume);
	Expect(!class'CoopSharedTurn'.static.FramesPlain(Interrupted, LastFrame(), Why), "a move an overwatch shot interrupted was judged plain");
	ExpectText("what interrupted the move", Why, "frame " $ Overwatch $ ": ability OverwatchShot");

	AbilityFrame(Alien, 'StandardMove', eInterruptionStatus_None);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "an alien's move was judged plain");

	Frame = `XCOMHISTORY.CreateNewGameState(true, XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext()));
	Frame.ModifyStateObject(class'XComGameState_Player', XCom.ObjectID);
	Submit(Frame);
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "a game rule frame was judged plain");

	// a range names the first frame that is not plain
	Expect(!class'CoopSharedTurn'.static.FramesPlain(First, LastFrame(), Why), "a range with a shot in it was judged plain");
	ExpectText("the first frame of the range that is not plain", Why, "frame " $ Shot $ ":");

	// the game's change frames: its count of a move and an enemy's knowledge are plain, any other is not
	ChangeFrame(Soldier, "Analytics Unit Moved");
	Expect(class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "the count of a move was judged not plain: " $ Why);
	ChangeFrame(Soldier, "Analytics Break Door");
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "a door's break was judged plain");
	ChangeFrame(Soldier, "Alerted Unit Update");
	Expect(!class'CoopSharedTurn'.static.FramePlain(LastFrame(), Why), "an alert's change was judged plain");

	KismetOps();
}

// The ops of a kismet frame (the replay builds a visualization only for an op that is an X2KismetSeqOpVisualizer), and the
// op's name in the frame's summary (XComGameStateContext_Kismet.SummaryString)
function KismetOps()
{
	local array<SequenceObject> Ops;
	local string Why;

	Ops.AddItem(new class'SeqEvent_UnitSawObject');
	Expect(class'CoopSharedTurn'.static.OpsShowNothing(Ops, Why), "a soldier's sight event was judged to show something: " $ Why);
	Ops[0] = new class'SeqCond_CompareUnit';
	Expect(class'CoopSharedTurn'.static.OpsShowNothing(Ops, Why), "a unit compare was judged to show something: " $ Why);
	Ops.AddItem(new class'SeqAct_PlayUnitVoiceover');
	Expect(!class'CoopSharedTurn'.static.OpsShowNothing(Ops, Why), "two ops of that name, one a voice, were judged to show nothing");
	ExpectText("what shows something", Why, "SeqAct_PlayUnitVoiceover");
	Ops.Length = 0;
	Expect(!class'CoopSharedTurn'.static.OpsShowNothing(Ops, Why), "an op this machine does not hold was judged to show nothing");

	ExpectStr("the op a kismet frame names", class'CoopSharedTurn'.static.KismetOpName("Kismet: SeqEvent_UnitSawObject_1"),
		"SeqEvent_UnitSawObject_1");
	ExpectStr("a kismet frame whose op this machine does not hold",
		class'CoopSharedTurn'.static.KismetOpName("Kismet: SeqOp not found: 'Plot_TUN_Subway_Guerilla_01.SeqEvent_UnitSawObject_1'"), "");
	ExpectStr("a summary that is not a kismet frame's", class'CoopSharedTurn'.static.KismetOpName("SeqEvent_UnitSawObject_1"), "");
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
