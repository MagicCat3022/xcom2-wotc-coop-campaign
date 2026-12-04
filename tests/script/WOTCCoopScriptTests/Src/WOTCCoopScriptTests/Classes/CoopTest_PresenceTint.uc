// A ring takes the colour of its player (CoopUnitFlag.OwnerColor) as the material's linear colour: each channel squared, so
// the ring looks like the hex on screen.
// Break: Tint passes the hex channels unsquared (a pale ring), or reads the pairs in the wrong order.
class CoopTest_PresenceTint extends CoopScriptTest;

function Run()
{
	local LinearColor C;

	C = class'CoopPresenceRing'.static.Tint("FDCE2B");
	ExpectInt("red", int(C.R * 1000), 984);
	ExpectInt("green", int(C.G * 1000), 652);
	ExpectInt("blue", int(C.B * 1000), 28);
	ExpectInt("opaque", int(C.A), 1);
}
