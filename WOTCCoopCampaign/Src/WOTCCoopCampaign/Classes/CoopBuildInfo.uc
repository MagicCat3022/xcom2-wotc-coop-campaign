// An id for this build of the mod (CoopModCheck refuses a partner on another build). The build (.scripts/build.ps1)
// writes the id of the mod's source (tools/build_id.ps1) into its copies of this class; the source keeps "unstamped".
class CoopBuildInfo extends Object;

const BUILD_ID = "unstamped";
