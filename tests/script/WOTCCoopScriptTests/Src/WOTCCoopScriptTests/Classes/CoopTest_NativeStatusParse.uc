// The native DLL's status line reads into its fields, and only a "coopnative 1" answer counts as a running DLL: no
// answer, the engine's text for a command it does not know, an error answer and another protocol do not.
// Break: CoopNative.Parse takes any answer that starts with "coopnative", or reads safe=1 as off.
class CoopTest_NativeStatusParse extends CoopScriptTest;

function Run()
{
	local CoopNative.NativeStatus Status;

	Status = class'CoopNative'.static.Parse("coopnative 1 version=0.3.0 exe=steam-8270065 safe=1 features=crash,heap");
	Expect(Status.bLoaded, "a status line reads as a running DLL");
	ExpectStr("version", Status.Version, "0.3.0");
	ExpectStr("exe", Status.Exe, "steam-8270065");
	Expect(Status.bSafe, "safe=1 reads as safe mode");
	ExpectStr("features", Status.Features, "crash,heap");
	Status = class'CoopNative'.static.Parse("coopnative 1 version=0.3.0 exe=unknown safe=0 features=");
	Expect(Status.bLoaded && !Status.bSafe, "safe=0 reads as no safe mode");
	ExpectStr("an unknown exe", Status.Exe, "unknown");
	Expect(!class'CoopNative'.static.Parse("").bLoaded, "no answer reads as no DLL");
	Expect(!class'CoopNative'.static.Parse("Command not recognized: coopnative status").bLoaded,
		"the engine's answer reads as no DLL");
	Expect(!class'CoopNative'.static.Parse("coopnative error unknown command \"stat\" (status, events, menu, play)").bLoaded,
		"an error answer reads as no DLL");
	Expect(!class'CoopNative'.static.Parse("coopnative 2 version=1.0.0 exe=steam-8270065 safe=0").bLoaded,
		"another protocol reads as no DLL");
}
