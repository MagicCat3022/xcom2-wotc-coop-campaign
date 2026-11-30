// The kismet state applies on a machine that holds levels the sender does not, and lacks levels the sender holds
// (CoopTacticalKismet.Match). The machine that creates a unit streams in its cinematic maps (the host's @dropunit
// ChosenWarlock brought CIN_XP_ChosenAssassin and CIN_XP_ChosenWarlock, 178 objects, run
// 20261129-210204-test_effects_guest); the host of a Chosen ambush builds the evac zone's BP_Evac_Zone (14 objects,
// run 20261129-210201-test_ambush_guestclock). Machine A, the sender, holds a cinematic map with two variables and
// a mission level with 300; machine B an evac zone blueprint with one variable and the same mission level. A's state
// applied on B sets each of B's mission variables to A's value and leaves B's blueprint variable as it was.
// Breaks: Match applies nothing when the sender's object count differs from this machine's (B's mission variables
// keep 0); Match pairs the two machines' objects by walking both lists in the order Sort leaves them (Sort leaves
// 300 objects out of order: most of B's mission variables keep 0, as in run 20261129-211803-test_effects_guest).
class CoopTest_KismetOneSidedLevels extends CoopScriptTest;

function Run()
{
	local array<SequenceObject> ObjectsA, ObjectsB;
	local array<Object> LevelsA, LevelsB;
	local array<string> KeysA, KeysB;
	local array<SeqVar_Int> MissionVariablesB;
	local array<int> Expected, Found;
	local Sequence MachineA, MachineB, CinematicA, MissionA, MissionB;
	local SeqVar_Int EvacB, Variable;
	local vector Origin, EvacSpot;
	local int i;

	EvacSpot.X = 4175;
	EvacSpot.Y = 47;
	MachineA = new(none, "OneSidedA") class'Sequence';
	MachineB = new(none, "OneSidedB") class'Sequence';
	CinematicA = AddKismetLevel(MachineA, "CIN_XP_ChosenWarlock", Origin, LevelsA, KeysA);
	AddKismetInt(CinematicA, "SeqVar_Int_0", 9, ObjectsA);
	AddKismetInt(CinematicA, "SeqVar_Int_1", 8, ObjectsA);
	EvacB = AddKismetInt(AddKismetLevel(MachineB, "BP_Evac_Zone_269", EvacSpot, LevelsB, KeysB), "SeqVar_Int_0", 4, ObjectsB);
	MissionA = AddKismetLevel(MachineA, "Obj_CovertEscape_Evac", Origin, LevelsA, KeysA);
	MissionB = AddKismetLevel(MachineB, "Obj_CovertEscape_Evac", Origin, LevelsB, KeysB);
	for (i = 0; i < 300; i++)
	{
		AddKismetInt(MissionA, "SeqVar_Int_" $ i, 1000 + i, ObjectsA);
		MissionVariablesB.AddItem(AddKismetInt(MissionB, "SeqVar_Int_" $ i, 0, ObjectsB));
		Expected.AddItem(1000 + i);
	}
	Expected.AddItem(4);

	SendKismet(ObjectsA, LevelsA, KeysA, ObjectsB, LevelsB, KeysB);
	foreach MissionVariablesB(Variable)
	{
		Found.AddItem(Variable.IntValue);
	}
	Found.AddItem(EvacB.IntValue);
	ExpectInts("machine B's mission variables, then its evac zone variable", Found, Expected);
}
