// A guest that ends the mission on its turn sends the host the mission end and its turn's frames. With the host's beat 23 s
// old (SilenceSeconds - BeatSeconds - 1 is 22) it sends neither: the host may count the guest as gone. At 22 s both
// go out.
// Break: CoopTacticalNet.SendTurnFrames does not ask CoopHeartbeat.HostLive.
class CoopTest_GuestTurnFramesHeldWhileHostSilent extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local array<byte> Params;

	Net = TestNet();
	GuestWithSlot();
	Params = class'CoopTacticalNet'.static.MissionEndParams(eUICombatLose_FailableGeneric, false);
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 23);
	Expect(!class'CoopTacticalNet'.static.SendTurnFrames("CoopMissionEnd", Params), "the frames went out at 23 s");
	ExpectInt("partial histories sent at 23 s", Net.PartialSends, 0);
	ExpectInt("mission ends sent at 23 s", Net.Count("CoopMissionEnd"), 0);

	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 22);
	Expect(class'CoopTacticalNet'.static.SendTurnFrames("CoopMissionEnd", Params), "the frames did not go out at 22 s");
	ExpectInt("partial histories sent at 22 s", Net.PartialSends, 1);
	ExpectInt("mission ends sent at 22 s", Net.Count("CoopMissionEnd"), 1);
}
