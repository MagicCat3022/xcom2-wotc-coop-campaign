// The ring of the other player's cursor glides between presence updates: each step moves toward the goal at the speed that
// reaches it within one send interval, never past it. A jump of more than 8 tiles, or to another floor, snaps.
// Break: NextStep moves the whole way at once (no glide), overshoots the goal, or Snaps compares the distance in 3D only
// (a floor change of 64 then reads as a short move) or never snaps.
class CoopTest_PresenceGlide extends CoopScriptTest;

function Run()
{
	local vector From, Goal, Step;
	local float Speed;

	From = vect(0, 0, 0);
	Goal = vect(96, 0, 0);
	Speed = VSize(Goal - From) / class'CoopPresenceRing'.const.GLIDE_SECONDS;
	Step = class'CoopPresenceRing'.static.NextStep(From, Goal, Speed, 0.1);
	ExpectInt("a tile away, 0.1 s of 0.3 s: a third of the way", int(Step.X), 32);
	Step = class'CoopPresenceRing'.static.NextStep(From, Goal, Speed, 0.5);
	ExpectInt("a frame longer than the glide: at the goal", int(Step.X), 96);
	Goal.X = 96 * 7;
	Expect(!class'CoopPresenceRing'.static.Snaps(From, Goal), "7 tiles glide");
	Goal.X = 96 * 9;
	Expect(class'CoopPresenceRing'.static.Snaps(From, Goal), "9 tiles snap");
	Expect(class'CoopPresenceRing'.static.Snaps(From, vect(96, 0, 64)), "a floor up snaps");
	Expect(!class'CoopPresenceRing'.static.Snaps(From, vect(96, 0, 32)), "half a floor glides");
}
