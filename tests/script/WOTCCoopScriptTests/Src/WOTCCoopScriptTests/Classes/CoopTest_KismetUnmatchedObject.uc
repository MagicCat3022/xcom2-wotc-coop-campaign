// An object that only the sender holds, in a level both machines hold, counts as not applied
// (CoopTacticalKismet.KismetMatch.Unmatched: the "WARNING kismet state not applied" line). The objects of a level
// only one machine holds do not: such levels are maps one machine streamed in for itself
// (CoopTest_KismetOneSidedLevels). Machine A, the sender, holds the mission level with two variables and a cinematic
// map; machine B the mission level with the first of the two variables and an evac zone blueprint with two.
// Break: Match counts every object without a match as unmatched (4: the cinematic map's and the blueprint's too).
class CoopTest_KismetUnmatchedObject extends CoopScriptTest;

function Run()
{
	local array<SequenceObject> ObjectsA, ObjectsB;
	local array<Object> LevelsA, LevelsB;
	local array<string> KeysA, KeysB;
	local Sequence MachineA, MachineB, MissionA, EvacB;
	local vector Origin, EvacSpot;

	EvacSpot.X = 4175;
	EvacSpot.Y = 47;
	MachineA = new(none, "UnmatchedA") class'Sequence';
	MachineB = new(none, "UnmatchedB") class'Sequence';
	MissionA = AddKismetLevel(MachineA, "Obj_HackWorkstation", Origin, LevelsA, KeysA);
	AddKismetInt(MissionA, "SeqVar_Int_0", 5, ObjectsA);
	AddKismetInt(MissionA, "SeqVar_Int_1", 6, ObjectsA);
	AddKismetInt(AddKismetLevel(MachineA, "CIN_XP_ChosenWarlock", Origin, LevelsA, KeysA), "SeqVar_Int_0", 9, ObjectsA);
	AddKismetInt(AddKismetLevel(MachineB, "Obj_HackWorkstation", Origin, LevelsB, KeysB), "SeqVar_Int_0", 0, ObjectsB);
	EvacB = AddKismetLevel(MachineB, "BP_Evac_Zone_269", EvacSpot, LevelsB, KeysB);
	AddKismetInt(EvacB, "SeqVar_Int_0", 4, ObjectsB);
	AddKismetInt(EvacB, "SeqVar_Int_1", 3, ObjectsB);

	ExpectInt("objects not applied in levels both machines hold",
		SendKismet(ObjectsA, LevelsA, KeysA, ObjectsB, LevelsB, KeysB).Unmatched, 1);
}
