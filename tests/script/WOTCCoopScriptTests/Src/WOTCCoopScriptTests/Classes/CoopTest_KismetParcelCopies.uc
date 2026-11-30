// The kismet state lines up between two machines whose parcel levels carry different instance numbers
// (CoopTacticalKismet.Order): the game names a parcel streamed in as a copy of its map M_<number>, each process
// counting for itself (lg_Factory_03_153 on the host, lg_Factory_03_259 on a guest, run
// 20261129-190949-test_kismetrelay). Here machine A has two copies of lg_Factory_03 (instances 99 and 100) and
// one of sm_Park_01 (98), machine B the same parcels at the same offsets as instances 153, 154 and 152; each
// variable's value names its parcel. Both machines order the values alike, with the same key check.
// Break: Order keys each object by its path name (the instance numbers sort the two lg_Factory_03 copies the other
// way round, and the key check differs).
class CoopTest_KismetParcelCopies extends CoopScriptTest;

function Run()
{
	local array<SequenceObject> ObjectsA, ObjectsB;
	local array<Object> LevelsA, LevelsB;
	local array<string> KeysA, KeysB;
	local array<CoopTacticalKismet.KismetObject> OrderA, OrderB;
	local CoopTacticalKismet Kismet;
	local Sequence MachineA, MachineB;
	local vector East, North, Origin;

	East.X = 960;
	North.Y = 960;
	MachineA = new(none, "MachineA") class'Sequence';
	MachineB = new(none, "MachineB") class'Sequence';
	AddParcel(MachineA, "lg_Factory_03_99", East, 1, ObjectsA, LevelsA, KeysA);
	AddParcel(MachineA, "lg_Factory_03_100", North, 2, ObjectsA, LevelsA, KeysA);
	AddParcel(MachineA, "sm_Park_01_98", Origin, 3, ObjectsA, LevelsA, KeysA);
	AddParcel(MachineB, "lg_Factory_03_154", North, 2, ObjectsB, LevelsB, KeysB);
	AddParcel(MachineB, "lg_Factory_03_153", East, 1, ObjectsB, LevelsB, KeysB);
	AddParcel(MachineB, "sm_Park_01_152", Origin, 3, ObjectsB, LevelsB, KeysB);

	Kismet = new class'CoopTacticalKismet';
	OrderA = Kismet.Order(ObjectsA, LevelsA, KeysA);
	OrderB = Kismet.Order(ObjectsB, LevelsB, KeysB);
	ExpectInts("machine B's values in machine A's order", Values(OrderB), Values(OrderA));
	ExpectInt("machine B's key check", class'CoopTacticalKismet'.static.KeyCheck(OrderB),
		class'CoopTacticalKismet'.static.KeyCheck(OrderA));
}

// A parcel level named LevelName at Offset, with a Main_Sequence holding one int variable of value Value
static function AddParcel(Sequence Machine, string LevelName, vector Offset, int Value, out array<SequenceObject> Objects,
	out array<Object> Levels, out array<string> Keys)
{
	local Sequence Parcel, Main;
	local SeqVar_Int Variable;

	Parcel = new(Machine, LevelName) class'Sequence';
	Main = new(Parcel, "Main_Sequence") class'Sequence';
	Variable = new(Main, "SeqVar_Int_3") class'SeqVar_Int';
	Variable.IntValue = Value;
	Objects.AddItem(Variable);
	Levels.AddItem(Parcel);
	Keys.AddItem(class'CoopTacticalKismet'.static.LevelKey(Parcel.Name, Offset));
}

static function array<int> Values(array<CoopTacticalKismet.KismetObject> Ordered)
{
	local array<int> Found;
	local CoopTacticalKismet.KismetObject Item;

	foreach Ordered(Item)
	{
		Found.AddItem(SeqVar_Int(Item.Object).IntValue);
	}
	return Found;
}
