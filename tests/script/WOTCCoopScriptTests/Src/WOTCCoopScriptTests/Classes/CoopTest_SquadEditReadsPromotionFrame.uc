// A guest's promotion screen makes the "Soldier Promotion" frame of UIArmory_Promotion.ComfirmAbilityCallback;
// CoopSquadEdit.ReadPromotion reads the edit from it (soldier, rank, branch, the ability points it cost), and Classify
// sends it to the host as a promotion. The frame stays out of the history.
// Break: ReadPromotion names another ability, reads no cost, or the frame is not sent.
class CoopTest_SquadEditReadsPromotionFrame extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local array<XComGameState> Frames;
	local XComGameState Frame;

	Build();
	RankUpTwice(Bob);
	Frame = NewFrame();
	XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Bob.ObjectID)).AbilityPoints = 3;
	Submit(Frame);
	Frame = PromotionFrame(Bob, 1, 1, 2);
	Frames.AddItem(Frame);
	ExpectInt("what the ruleset does with the promotion frame", class'CoopSquadEdit'.static.Classify(Frames, Edit),
		class'CoopSquadEdit'.const.FRAME_RELAY);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectInt("the kind", Edit.Kind, class'CoopSquadEdit'.const.EDIT_PROMOTE);
	ExpectInt("the soldier", Edit.Soldier, Bob.ObjectID);
	ExpectInt("the rank", Edit.Rank, 1);
	ExpectInt("the branch", Edit.Branch, 1);
	ExpectInt("the cost", Edit.Cost, 2);
	Expect(!class'CoopSquadEdit'.static.Picked(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Bob.ObjectID)), 1, 1),
		"Bob holds the ability of a frame that never went in");
}
