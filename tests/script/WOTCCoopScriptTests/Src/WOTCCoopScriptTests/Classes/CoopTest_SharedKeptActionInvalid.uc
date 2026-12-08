// A kept action that follows other players' kept actions is checked by the game's own Validate before it goes out, and
// dropped when that fails (the game builds nothing from an invalid action and says nothing: the player would never be
// asked again). Here no frame changed the action, and its soldier is not in the history: Validate fails.
// It has no primary target, so the notice says the situation changed.
// Break: CoopSharedTurn.KeptCheck does not call Validate, or calls its refusal a change of a target.
class CoopTest_SharedKeptActionInvalid extends CoopScriptTest;

function Run()
{
	local XComGameStateContext_Ability Context;

	SharedTurnGuest(2);
	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject.ObjectID = 4242;
	class'CoopSharedTurn'.default.PendingFrames = class'CoopSharedTurn'.static.Frames();
	class'CoopSharedTurn'.default.FramesAtGrant = class'CoopSharedTurn'.static.Frames();
	// 1: the action is dropped as a change, not as a change of a target (CoopSharedTurn.KEPT_CHANGED)
	ExpectInt("what the check found", class'CoopSharedTurn'.static.KeptCheck(Context), 1);
}
