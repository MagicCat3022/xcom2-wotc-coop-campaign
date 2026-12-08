// A kept order goes to the other machines as one line: the soldier and its tile, the object aimed at and its tile, the
// spot, the path. It comes back as it was. "-" and a line with fields missing are no order.
// Break: CoopKeptOrder.Encode or Decode drops, moves or rounds a field, or takes a short line for an order.
class CoopTest_KeptOrderEncoded extends CoopScriptTest;

function Run()
{
	local CoopKeptOrder.KeptMarks Marks, Back;

	Marks.bOn = true;
	Marks.Unit = 12;
	Marks.UnitTile.X = 3;
	Marks.UnitTile.Y = 4;
	Marks.UnitTile.Z = 1;
	Marks.Target = 15;
	Marks.TargetTile.X = 7;
	Marks.TargetTile.Y = 8;
	Marks.TargetTile.Z = 2;
	Marks.Spot.X = 100;
	Marks.Spot.Y = 200;
	Marks.Spot.Z = 64;
	Marks.Path = "1:2:3;4:5:6";
	ExpectStr("the line", class'CoopKeptOrder'.static.Encode(Marks), "12,3,4,1,15,7,8,2,100,200,64,1:2:3;4:5:6");

	Back = class'CoopKeptOrder'.static.Decode("12,3,4,1,15,7,8,2,100,200,64,1:2:3;4:5:6");
	Expect(Back.bOn, "the line came back as no order");
	ExpectInt("the soldier", Back.Unit, 12);
	ExpectInts("the soldier's tile", Ints(Back.UnitTile.X, Back.UnitTile.Y, Back.UnitTile.Z), Ints(3, 4, 1));
	ExpectInt("the object aimed at", Back.Target, 15);
	ExpectInts("its tile", Ints(Back.TargetTile.X, Back.TargetTile.Y, Back.TargetTile.Z), Ints(7, 8, 2));
	ExpectInts("the spot", Ints(int(Back.Spot.X), int(Back.Spot.Y), int(Back.Spot.Z)), Ints(100, 200, 64));
	ExpectStr("the path", Back.Path, "1:2:3;4:5:6");

	Marks.bOn = false;
	ExpectStr("the line of no order", class'CoopKeptOrder'.static.Encode(Marks), "-");
	Expect(!class'CoopKeptOrder'.static.Decode("-").bOn, "\"-\" came back as an order");
	Expect(!class'CoopKeptOrder'.static.Decode("12,3,4,1,15,7,8,2,100,200,64").bOn, "a line with no path came back as an order");
}
