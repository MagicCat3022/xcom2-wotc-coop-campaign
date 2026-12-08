// Without a working native DLL this machine neither hosts nor joins, and the refusal names the DLL's problem: here
// safe mode, then no answer at all (the commandlet runs no DLL). Every host and join path of the mod goes through
// CoopLink.HostOpen or CoopLink.GuestConnect, which ask CoopRequirements.
// Break: CoopRequirements.Problem leaves out CoopNative.Problem.
class CoopTest_NativeRefusesHostJoin extends CoopScriptTest;

function Run()
{
	TestNet();
	HostRuleset();
	class'CoopSteamJoin'.default.bStarting = false;
	class'CoopLink'.default.GuestHost = "";
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.HostPort = 0;
	class'CoopRequirements'.default.TestProblem = "";
	class'CoopNative'.default.TestStatus = "coopnative 1 version=0.3.0 exe=steam-8270065 safe=1 features=crash";

	ExpectText("the refusal in safe mode", class'CoopRequirements'.static.Problem(), "started in safe mode");
	Expect(!class'CoopLink'.static.HostOpen(7781), "a host in safe mode opened a server");
	ExpectInt("the refused host's port", class'CoopLink'.default.HostPort, 0);
	Expect(!class'CoopLink'.static.GuestConnect("10.0.0.12", 7778), "a join in safe mode connected");
	ExpectStr("the refused join's host", class'CoopLink'.default.GuestHost, "");

	class'CoopNative'.default.bTestAnswers = false;
	class'CoopNative'.default.StatusLine = "";
	ExpectText("the refusal without the DLL", class'CoopRequirements'.static.Problem(), "Run install.ps1 again");
	Expect(class'CoopRequirements'.static.Refuse("join"), "a machine without the DLL may join");
}
