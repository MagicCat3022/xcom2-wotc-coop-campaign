// The package carries the build id of its source: CoopBuildInfo.BUILD_ID holds the eight hex digits that the build
// writes into its copy of the class (tools/build_mod.ps1, tools/build_id.ps1), not the source's "unstamped".
// Break: the build compiles CoopBuildInfo as the source has it (build_mod.ps1 passes no id, or the hook in
// .scripts/build.ps1 writes none).
class CoopTest_BuildIdStamped extends CoopScriptTest;

function Run()
{
	local string Id;
	local int i;

	Id = class'CoopBuildInfo'.const.BUILD_ID;
	ExpectInt("the length of the build id \"" $ Id $ "\"", Len(Id), 8);
	for (i = 0; i < Len(Id); i++)
	{
		Expect(InStr("0123456789abcdef", Mid(Id, i, 1)) != INDEX_NONE, "the build id \"" $ Id $ "\" is not hex");
	}
}
