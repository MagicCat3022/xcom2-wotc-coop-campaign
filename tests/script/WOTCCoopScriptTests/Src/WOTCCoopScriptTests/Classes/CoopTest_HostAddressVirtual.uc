// The host dialog does not offer a private address ending in .1 (the PC's side of WSL's, Hyper-V's or VirtualBox's
// network: friends cannot reach it), warns that another address in 172.16.0.0/12 (WSL, Hyper-V and Docker adapters)
// or 169.254.0.0/16 (no network address) can belong to a virtual adapter, and shows a home network's address plainly.
// Break: CoopMenu.AddressKind drops the .1 rule or applies it to public addresses, ends the 172.16.0.0/12 range one
// step early or late, or drops 169.254.0.0/16.
class CoopTest_HostAddressVirtual extends CoopScriptTest;

function Run()
{
	ExpectStr("WSL's adapter", class'CoopMenu'.static.AddressKind("172.19.64.1"), "virtual");
	ExpectStr("VirtualBox's host-only adapter", class'CoopMenu'.static.AddressKind("192.168.56.1"), "virtual");
	ExpectStr("a 10.x network's .1", class'CoopMenu'.static.AddressKind("10.0.0.1"), "virtual");
	ExpectStr("a public address ending in .1", class'CoopMenu'.static.AddressKind("11.0.0.1"), "network");
	ExpectStr("the 172 range's first address", class'CoopMenu'.static.AddressKind("172.16.0.2"), "maybe virtual");
	ExpectStr("the 172 range's last address", class'CoopMenu'.static.AddressKind("172.31.255.254"), "maybe virtual");
	ExpectStr("an address just below the 172 range", class'CoopMenu'.static.AddressKind("172.15.255.254"), "network");
	ExpectStr("an address just above the 172 range", class'CoopMenu'.static.AddressKind("172.32.0.2"), "network");
	ExpectStr("a link-local address", class'CoopMenu'.static.AddressKind("169.254.10.20"), "maybe virtual");
	ExpectStr("a home network's address", class'CoopMenu'.static.AddressKind("192.168.5.103"), "network");
}
