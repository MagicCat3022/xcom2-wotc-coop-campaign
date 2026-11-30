// A join's loading screen tells the player what to check once its connection attempt has had no answer for 20 s:
// not at 19 s, and no longer once the host answered with a slot.
// Break: CoopMissionLoading.NoAnswerLineAt shows the line from 19 s or only from 21 s, or keeps it once the campaign
// is on its way (STEP_JOINING).
class CoopTest_NoAnswerAfter20s extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopMissionLoading'.default.bJoin = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_BUILDING;
	ExpectStr("at 19 s", class'CoopMissionLoading'.static.NoAnswerLineAt(19), "");
	ExpectStr("at 20 s", class'CoopMissionLoading'.static.NoAnswerLineAt(20),
		"No answer yet. Check the address, the port forward, or Tailscale.");
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_JOINING;
	ExpectStr("once the host answered", class'CoopMissionLoading'.static.NoAnswerLineAt(40), "");
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bJoin = false;
}
