// The marks of an order come from the action the player confirmed: a move shows its path and where it ends; an attack
// shows the soldier and the object aimed at (its tile); an ability aimed at the soldier itself, or at nothing, shows the
// soldier only; a grenade shows the spot aimed at.
// Break: CoopKeptOrder.FromContext takes the soldier for its own target, loses the path or its end, takes the path's
// first point for its end, or misses the spot.
class CoopTest_KeptOrderMarksFromContext extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit Soldier, Enemy;
	local XComGameStateContext_Ability Context;
	local CoopKeptOrder.KeptMarks Marks;
	local PathingInputData Path;
	local PathPoint Point;
	local vector Spot;

	Frame = NewFrame();
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Enemy = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Submit(Frame);

	// a move over three corners
	Context = NewContext(Soldier);
	Path.MovingUnitRef = Soldier.GetReference();
	Point.Position.X = 96;
	Path.MovementData.AddItem(Point);
	Point.Position.X = 192;
	Point.Position.Y = 96;
	Path.MovementData.AddItem(Point);
	Point.Position.X = 288;
	Point.Position.Z = 64;
	Path.MovementData.AddItem(Point);
	Context.InputContext.MovementPaths.AddItem(Path);
	Marks = class'CoopKeptOrder'.static.FromContext(Context);
	ExpectStr("a move", class'CoopKeptOrder'.static.Kind(Marks), "move");
	ExpectStr("its path", Marks.Path, "96:0:0;192:96:0;288:96:64");
	ExpectInts("where it ends", Ints(int(Marks.Spot.X), int(Marks.Spot.Y), int(Marks.Spot.Z)), Ints(288, 96, 64));
	ExpectInt("the soldier", Marks.Unit, Soldier.ObjectID);

	// a shot at the enemy
	Context = NewContext(Soldier);
	Context.InputContext.PrimaryTarget = Enemy.GetReference();
	Marks = class'CoopKeptOrder'.static.FromContext(Context);
	ExpectStr("a shot", class'CoopKeptOrder'.static.Kind(Marks), "aim");
	ExpectInt("the object aimed at", Marks.Target, Enemy.ObjectID);
	ExpectInts("its tile", Ints(Marks.TargetTile.X, Marks.TargetTile.Y, Marks.TargetTile.Z),
		Ints(Enemy.TileLocation.X, Enemy.TileLocation.Y, Enemy.TileLocation.Z));

	// Overwatch: the soldier is its own target
	Context = NewContext(Soldier);
	Context.InputContext.PrimaryTarget = Soldier.GetReference();
	Marks = class'CoopKeptOrder'.static.FromContext(Context);
	ExpectStr("an ability aimed at the soldier itself", class'CoopKeptOrder'.static.Kind(Marks), "self");
	ExpectInt("its target", Marks.Target, 0);

	// a grenade at a spot
	Context = NewContext(Soldier);
	Spot.X = 480;
	Spot.Y = 576;
	Spot.Z = 0;
	Context.InputContext.TargetLocations.AddItem(Spot);
	Marks = class'CoopKeptOrder'.static.FromContext(Context);
	ExpectStr("a grenade", class'CoopKeptOrder'.static.Kind(Marks), "spot");
	ExpectInts("the spot", Ints(int(Marks.Spot.X), int(Marks.Spot.Y), int(Marks.Spot.Z)), Ints(480, 576, 0));
}

function XComGameStateContext_Ability NewContext(XComGameState_Unit Soldier)
{
	local XComGameStateContext_Ability Context;

	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject = Soldier.GetReference();
	return Context;
}
