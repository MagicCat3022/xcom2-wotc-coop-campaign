// The host dialog shows an address in Tailscale's range 100.64.0.0/10 on its Tailscale line, and an address just
// outside that range on its same-network line.
// Break: CoopMenu.AddressKind ends the Tailscale range one step early or late (Second < 127, Second > 64).
class CoopTest_HostAddressTailscale extends CoopScriptTest;

function Run()
{
	ExpectStr("the range's first address", class'CoopMenu'.static.AddressKind("100.64.0.1"), "tailscale");
	ExpectStr("the range's last address", class'CoopMenu'.static.AddressKind("100.127.255.254"), "tailscale");
	ExpectStr("an address just below the range", class'CoopMenu'.static.AddressKind("100.63.255.254"), "network");
	ExpectStr("an address just above the range", class'CoopMenu'.static.AddressKind("100.128.0.1"), "network");
}
