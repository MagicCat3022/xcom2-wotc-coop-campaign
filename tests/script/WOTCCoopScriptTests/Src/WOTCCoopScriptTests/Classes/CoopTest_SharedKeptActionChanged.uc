// A kept action that follows the frames of other players' kept actions goes out only when none of those frames changed
// what it was built on: a state of its soldier, of its primary target or of a target in its area, or a unit that now
// stands on a tile of its path. Frames before the confirm and frames of other units off the path leave it as it was.
// A script test cannot change a unit (a later frame's copy of a unit looks its template up, which a commandlet
// cannot) or move one (the tile is the unit's own to set), so the soldier and the targets are objects of another
// class (players), and a unit that stands on the path is a new one, with the tile it was made with.
// A change of a target is told apart from the rest (the notice then says the ability is not available for that target).
// Break: CoopSharedTurn.KeptChange ignores the soldier, the primary target, the area's targets or the units on the
// path (or their floor: a unit one floor up is no obstacle), counts the frames from before the confirm, or calls a
// change of the soldier or the path a change of a target, or the other way round.
class CoopTest_SharedKeptActionChanged extends CoopScriptTest;

// the action stands; its soldier or path changed; a target changed (CoopSharedTurn.KEPT_*)
const STANDS = 0;
const CHANGED = 1;
const TARGET_CHANGED = 2;

var XComGameState_Player Source, Target, Area;

function Run()
{
	local XComGameState Frame;
	local XComGameStateContext_Ability Context;
	local XComGameState_Unit Unit;
	local TTile Tile;

	SharedTurnGuest(2);
	Frame = NewFrame();
	Source = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Target = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Area = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Submit(Frame);

	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject = Source.GetReference();
	Context.InputContext.PrimaryTarget = Target.GetReference();
	Context.InputContext.MultiTargets.AddItem(Area.GetReference());

	// a state of the primary target before the confirm: the player saw it
	Touch(Target);
	Confirm();
	ExpectInt("a frame from before the confirm", Change(Context), STANDS);

	// a unit that appears one tile aside of the path
	Confirm();
	Unit = NewUnit();
	Tile = Unit.TileLocation;
	Tile.X += 1;
	PathOver(Context, Tile);
	ExpectInt("a unit off the path", Change(Context), STANDS);

	// a unit that appears under the path's tile, one floor below
	Confirm();
	Unit = NewUnit();
	Tile = Unit.TileLocation;
	Tile.Z += 1;
	PathOver(Context, Tile);
	ExpectInt("a unit one floor below the path", Change(Context), STANDS);

	// a unit that appears on the path's tile
	Confirm();
	Unit = NewUnit();
	PathOver(Context, Unit.TileLocation);
	ExpectInt("a unit on a tile of the path", Change(Context), CHANGED);

	Confirm();
	Touch(Target);
	ExpectInt("a frame of the primary target", Change(Context), TARGET_CHANGED);

	Confirm();
	Touch(Area);
	ExpectInt("a frame of a target in the area", Change(Context), TARGET_CHANGED);

	Confirm();
	Touch(Source);
	ExpectInt("a frame of the action's soldier", Change(Context), CHANGED);
}

// The action's one path, over Tile
function PathOver(XComGameStateContext_Ability Context, TTile Tile)
{
	local PathingInputData Path;

	Path.MovingUnitRef = Source.GetReference();
	Path.MovementTiles.AddItem(Tile);
	Context.InputContext.MovementPaths.Length = 0;
	Context.InputContext.MovementPaths.AddItem(Path);
}

// What the frames since the confirm did to the action
function int Change(XComGameStateContext_Ability Context)
{
	class'CoopSharedTurn'.default.FramesAtGrant = class'CoopSharedTurn'.static.Frames();
	return class'CoopSharedTurn'.static.KeptChange(Context);
}

// The player confirms now: the history as it is
function Confirm()
{
	class'CoopSharedTurn'.default.PendingFrames = class'CoopSharedTurn'.static.Frames();
}

// A frame that holds a state of Object
function Touch(XComGameState_Player Object)
{
	local XComGameState Frame;

	Frame = NewFrame();
	Frame.ModifyStateObject(class'XComGameState_Player', Object.ObjectID);
	Submit(Frame);
}

// A frame with a new unit
function XComGameState_Unit NewUnit()
{
	local XComGameState Frame;
	local XComGameState_Unit Unit;

	Frame = NewFrame();
	Unit = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Submit(Frame);
	return Unit;
}
