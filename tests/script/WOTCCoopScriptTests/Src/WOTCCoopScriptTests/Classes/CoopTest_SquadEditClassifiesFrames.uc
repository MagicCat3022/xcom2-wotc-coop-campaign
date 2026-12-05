// What a guest's frames are while its Squad Select view is open (CoopSquadEdit.Classify): the equip, drop and promotion
// frames are relayed, the frames that set the intro flags and the strip frames are dropped by name, any other frame that
// changes a soldier is dropped, and a frame that changes none of the squad's objects goes on.
// Break: Classify sends a strip or intro frame to the host, lets a frame that changes a soldier into the guest's history,
// or drops a frame that is none of the squad's.
class CoopTest_SquadEditClassifiesFrames extends CoopSquadEditFixture;

function Run()
{
	local array<XComGameState> Frames;
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local int Relay, Drop, Pass;

	Relay = class'CoopSquadEdit'.const.FRAME_RELAY;
	Drop = class'CoopSquadEdit'.const.FRAME_DROP;
	Pass = class'CoopSquadEdit'.const.FRAME_PASS;
	Build();
	Frame = LoadoutEquipFrame(Bob, Rifle.ObjectID);
	ExpectInt("an equip", Of(Frame), Relay);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Update Played Armor Intro List", true, false);
	ExpectInt("the armor intro list", Of(Frame), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Update Equip Item Intro List", true, false);
	ExpectInt("the item intro list", Of(Frame), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Strip Gear", false, true);
	ExpectInt("a strip", Of(Frame), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Reset Available Equipment", false, true);
	ExpectInt("a reset of the stripped gear", Of(Frame), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Weapon Upgrade", false, true);
	ExpectInt("another frame that changes a soldier", Of(Frame), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = NamedFrame("Geoscape Pause", false, false);
	ExpectInt("a frame that changes no soldier, item or XComHQ", Of(Frame), Pass);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Equip Item");
	Frames.AddItem(Frame);
	ExpectInt("an equip frame that equips nothing", class'CoopSquadEdit'.static.Classify(Frames, Edit), Drop);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
}

function int Of(XComGameState Frame)
{
	local array<XComGameState> Frames;
	local CoopSquadEdit.SquadEdit Edit;

	Frames.AddItem(Frame);
	return class'CoopSquadEdit'.static.Classify(Frames, Edit);
}

// A frame named Info that changes XComHQ (bHQ) or Bob
function XComGameState NamedFrame(string Info, bool bHQ, bool bUnit)
{
	local XComGameState Frame;

	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(Info);
	if (bHQ)
	{
		Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID);
	}
	if (bUnit)
	{
		Frame.ModifyStateObject(class'XComGameState_Unit', Bob.ObjectID);
	}
	return Frame;
}
