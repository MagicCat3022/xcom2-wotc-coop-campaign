// The kismet state lines up between two machines whose parcel levels carry different instance numbers
// (CoopTacticalKismet.KeyObjects): the game names a parcel streamed in as a copy of its map M_<number>, each process
// counting for itself (lg_Factory_03_153 on the host, lg_Factory_03_259 on a guest, run
// 20261129-190949-test_kismetrelay). Here machine A has two copies of lg_Factory_03 (instances 99 and 100) and
// one of sm_Park_01 (98), machine B the same parcels at the same offsets as instances 153, 154 and 152. Each of A's
// variables holds a value that names its parcel, each of B's 0. A's state applied on B gives each of B's variables
// the value of the parcel at its offset.
// Break: LevelKey keeps the instance number (no key of A's copies is one of B's: B's variables keep 0).
class CoopTest_KismetParcelCopies extends CoopScriptTest;

function Run()
{
	local array<SequenceObject> ObjectsA, ObjectsB;
	local array<Object> LevelsA, LevelsB;
	local array<string> KeysA, KeysB;
	local Sequence MachineA, MachineB;
	local SeqVar_Int East153, North154, Park152;
	local vector East, North, Origin;

	East.X = 960;
	North.Y = 960;
	MachineA = new(none, "MachineA") class'Sequence';
	MachineB = new(none, "MachineB") class'Sequence';
	AddParcel(MachineA, "lg_Factory_03_99", East, 1, ObjectsA, LevelsA, KeysA);
	AddParcel(MachineA, "lg_Factory_03_100", North, 2, ObjectsA, LevelsA, KeysA);
	AddParcel(MachineA, "sm_Park_01_98", Origin, 3, ObjectsA, LevelsA, KeysA);
	North154 = AddParcel(MachineB, "lg_Factory_03_154", North, 0, ObjectsB, LevelsB, KeysB);
	East153 = AddParcel(MachineB, "lg_Factory_03_153", East, 0, ObjectsB, LevelsB, KeysB);
	Park152 = AddParcel(MachineB, "sm_Park_01_152", Origin, 0, ObjectsB, LevelsB, KeysB);

	SendKismet(ObjectsA, LevelsA, KeysA, ObjectsB, LevelsB, KeysB);
	ExpectInts("machine B's variables in lg_Factory_03_153, lg_Factory_03_154 and sm_Park_01_152",
		Ints(East153.IntValue, North154.IntValue, Park152.IntValue), Ints(1, 2, 3));
}

// A parcel level named LevelName at Offset, with a Main_Sequence holding one int variable of value Value
static function SeqVar_Int AddParcel(Sequence Machine, string LevelName, vector Offset, int Value,
	out array<SequenceObject> Objects, out array<Object> Levels, out array<string> Keys)
{
	return AddKismetInt(AddKismetLevel(Machine, LevelName, Offset, Levels, Keys), "SeqVar_Int_3", Value, Objects);
}
