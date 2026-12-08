// Co-op refuses on this machine when the native DLL does not answer, does not know this XCom2.exe, or runs in safe
// mode, and each refusal names its cause and what the player does about it. A known exe outside safe mode passes. The
// last checks ask the real console: the commandlet runs no DLL, so the answer is none, and the hello says so.
// Break: CoopNative.Problem passes an unknown exe or safe mode, gives two causes one text, or takes no answer for a
// running DLL.
class CoopTest_NativeRefusals extends CoopScriptTest;

function Run()
{
	class'CoopNative'.default.bTestAnswers = true;
	class'CoopNative'.default.TestStatus = "coopnative 1 version=0.3.0 exe=steam-8270065 safe=0 features=crash";
	class'CoopNative'.default.StatusLine = "";
	ExpectStr("a known exe outside safe mode, asked again after no answer", class'CoopNative'.static.Problem(), "");
	class'CoopNative'.default.StatusLine = "coopnative 1 version=0.3.0 exe=unknown safe=0 features=";
	ExpectText("an unknown exe", class'CoopNative'.static.Problem(), "this XCom2.exe is another version");
	class'CoopNative'.default.StatusLine = "coopnative 1 version=0.3.0 exe=steam-8270065 safe=1 features=crash";
	ExpectText("safe mode", class'CoopNative'.static.Problem(), "started in safe mode");
	class'CoopNative'.default.StatusLine = "";
	class'CoopNative'.default.TestStatus = "";
	ExpectText("no answer", class'CoopNative'.static.Problem(), "Run install.ps1 again");

	class'CoopNative'.default.bTestAnswers = false;
	class'CoopNative'.default.StatusLine = "";
	ExpectText("no DLL in the commandlet", class'CoopNative'.static.Problem(), "Run install.ps1 again");
	ExpectStr("the hello without a DLL", class'CoopNative'.static.HelloText(), "none");
}
