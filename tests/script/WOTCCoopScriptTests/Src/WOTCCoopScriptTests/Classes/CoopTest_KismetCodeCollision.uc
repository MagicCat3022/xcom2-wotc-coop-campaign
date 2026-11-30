// Two keys with one code: Obj_HackWorkstation@0,0,0.Main_Sequence.SeqVar_2BuPDI6F and
// Obj_HackWorkstation@0,0,0.Main_Sequence.SeqVar_6PMcYIxc, whose CRC (XComEngine.GetStringCRC, the engine's
// appStrCrc) is -1275570620 for both. Machine A, the sender, holds both, of values 2 and 1; machine B holds the first,
// of value 0. B cannot tell which of the sender's two values is its variable's (CoopTacticalKismet.Match): its
// variable keeps 0.
// Break: Match applies a code two of the sender's objects share (B's variable takes 1, the value of the other one).
class CoopTest_KismetCodeCollision extends CoopScriptTest;

function Run()
{
	local array<SequenceObject> ObjectsA, ObjectsB;
	local array<Object> LevelsA, LevelsB;
	local array<string> KeysA, KeysB;
	local Sequence MachineA, MachineB, MissionA;
	local SeqVar_Int VariableB;
	local vector Origin;

	MachineA = new(none, "CollisionA") class'Sequence';
	MachineB = new(none, "CollisionB") class'Sequence';
	MissionA = AddKismetLevel(MachineA, "Obj_HackWorkstation", Origin, LevelsA, KeysA);
	AddKismetInt(MissionA, "SeqVar_2BuPDI6F", 2, ObjectsA);
	AddKismetInt(MissionA, "SeqVar_6PMcYIxc", 1, ObjectsA);
	VariableB = AddKismetInt(AddKismetLevel(MachineB, "Obj_HackWorkstation", Origin, LevelsB, KeysB), "SeqVar_2BuPDI6F", 0,
		ObjectsB);

	SendKismet(ObjectsA, LevelsA, KeysA, ObjectsB, LevelsB, KeysB);
	ExpectInt("machine B's variable", VariableB.IntValue, 0);
}
