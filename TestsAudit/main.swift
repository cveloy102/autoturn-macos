import Foundation
import Darwin

var checks = 0, failures = 0
func check(_ condition: Bool, _ name: String) {
    checks += 1
    if !condition { failures += 1; print("FAIL: \(name)") }
}
func rejects(_ action: () throws -> Void) -> Bool {
    do { try action(); return false } catch { return true }
}
let key = Data(repeating: 7, count: 32).base64EncodedString()
let config = "[Interface]\nPrivateKey=\(key)\nAddress=10.0.0.2/32\nDNS=1.1.1.1\n[Peer]\nPublicKey=\(key)\nEndpoint=198.51.100.10:51820\nAllowedIPs=0.0.0.0/0\n"
let profile = try Profile.parse(config, name: "Audit")
// The router need not provide DNS (e.g. tethering with separate DHCP DNS).
// Global/DNS includes supplemental VPN resolvers and must never feed the core.
var networkValues: [String:[String:Any]] = [
    "State:/Network/Global/IPv4":["PrimaryService":"wifi","PrimaryInterface":"en0"],
    "State:/Network/Service/wifi/IPv4":["InterfaceName":"en0","Router":"192.0.2.1"],
    "State:/Network/Service/wifi/DNS":["ServerAddresses":["192.0.2.53","192.0.2.54"]],
    "State:/Network/Global/DNS":["ServerAddresses":["172.29.255.2"]]
]
func testPhysical() -> PhysicalNetwork { PhysicalNetwork.read { networkValues[$0] } }
check(testPhysical().dnsServers == ["192.0.2.53","192.0.2.54"],"Physical DNS comes from DHCP, not gateway or our global resolver")
networkValues["Setup:/Network/Service/wifi/DNS"] = ["ServerAddresses":["192.0.2.99"]]
check(testPhysical().dnsServers == ["192.0.2.99"],"Manual DNS overrides DHCP DNS")
networkValues["Setup:/Network/Service/wifi/DNS"] = ["ServerAddresses":[]]
check(testPhysical().dnsServers == ["192.0.2.53","192.0.2.54"],"Empty manual DNS preserves DHCP DNS")
networkValues["State:/Network/Service/wifi/DNS"] = ["ServerAddresses":["2001:db8::53","192.0.2.53","invalid"]]
check(testPhysical().dnsServers == ["192.0.2.53","2001:db8::53"],"Invalid DNS is excluded and IPv4 DNS is preferred")
networkValues["State:/Network/Service/wifi/DNS"] = nil
check(testPhysical().dnsServers.isEmpty,"Missing DNS fabricated a resolver from the gateway or Global/DNS")
networkValues["State:/Network/Global/IPv4"] = ["PrimaryService":"other","PrimaryInterface":"en1"]
networkValues["State:/Network/Service/other/IPv4"] = ["InterfaceName":"en1","Router":"198.51.100.1"]
networkValues["State:/Network/Service/other/DNS"] = ["ServerAddresses":["198.51.100.53"]]
check(testPhysical().dnsServers == ["198.51.100.53"],"Network switch reused the previous service's DNS")
func endpointDNSReply(_ query:Data,_ bytes:[UInt8]) -> Data {
    var response = Array(query); response[2] = 0x81; response[3] = 0x80; response[6] = 0; response[7] = 1
    response += [0xc0,12,0,1,0,1,0,0,0,60,0,4] + bytes
    return Data(response)
}
let resolverNetwork = PhysicalNetwork(interface:"en0",gateway:"192.0.2.1",service:"dns",dnsServers:["192.0.2.53","192.0.2.54"])
var resolverServers: [String] = []
let endpointAddress = try EndpointResolver.resolve("vpn.example",physical:resolverNetwork,exchange:{ query,server,iface in
    resolverServers.append(server)
    check(iface == "en0","Endpoint DNS did not bind the physical interface")
    return endpointDNSReply(query,server == "192.0.2.53" ? [198,18,0,197] : [203,0,113,10])
})
check(endpointAddress == "203.0.113.10" && resolverServers == ["192.0.2.53","192.0.2.54"],"Endpoint resolver accepted fake IP or queried gateway instead of actual DNS")
check(rejects { _ = try EndpointResolver.resolve("vpn.example",physical:resolverNetwork,exchange:{ query,_,_ in endpointDNSReply(query,[198,19,0,1]) }) },"Synthetic-only DNS answers escaped endpoint resolution")
check(rejects { _ = try EndpointResolver.resolve("198.18.0.197",physical:resolverNetwork) },"Literal fake endpoint bypassed DNS validation")
check(try EndpointResolver.resolve("203.0.113.20",physical:PhysicalNetwork()) == "203.0.113.20","Literal real endpoint unnecessarily required network DNS")
check(!Profile.isIP("192.0.2.1\0unexpected"), "IP validation rejects embedded NUL before C conversion")
check(!Profile.validCIDR("192.0.2.1\0unexpected/32"), "CIDR validation rejects embedded NUL")
check(rejects { _ = try RoutingIPImport.parse("192.0.2.1\0unexpected") }, "IP-list import rejects embedded NUL")
for cidr in ["/192.0.2.1/32", "192.0.2.1/32/", "192.0.2.1//32", "192.0.2.1/+32", "2001:db8::1/128/"] {
    check(!Profile.validCIDR(cidr), "Malformed CIDR rejected: \(cidr)")
    check(rejects { _ = try RoutingIPImport.parse(cidr) }, "IP import rejects malformed CIDR: \(cidr)")
}
for endpoint in ["-bad.example:51820", "bad..example:51820", "host:evil:51820", "999.999.999.999:51820", "2001:db8::1:51820"] {
    check(rejects { _ = try Profile.parse(config.replacingOccurrences(of: "198.51.100.10:51820", with: endpoint), name: "Audit") }, "Malformed endpoint rejected: \(endpoint)")
}
for endpoint in ["vpn.example:51820", "198.51.100.10:51820"] {
    check(!rejects { _ = try Profile.parse(config.replacingOccurrences(of: "198.51.100.10:51820", with: endpoint), name: "Audit") }, "Valid endpoint accepted: \(endpoint)")
}
check(rejects { _ = try Profile.parse(config.replacingOccurrences(of: "198.51.100.10:51820", with: "[2001:db8::1]:51820"), name: "Audit") }, "Unsupported IPv6 Endpoint rejected before connect")
func readLine(_ payload: String, limit: Int) throws -> Data {
    var fds: [Int32] = [-1, -1]
    guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else { throw AppError.message("socketpair failed") }
    defer { close(fds[0]); close(fds[1]) }
    try IPC.write(Data(payload.utf8), fd: fds[0]); shutdown(fds[0], SHUT_WR)
    return try IPC.readLine(fd: fds[1], limit: limit)
}
check(rejects { _ = try readLine("123456789\n", limit: 8) }, "IPC enforces limit before newline in same read")
check((try? readLine("12345678\n", limit: 8)) == Data("12345678".utf8), "IPC accepts line exactly at limit")
check(rejects { _ = try readLine("123456789", limit: 8) }, "IPC rejects oversized unterminated line")
check((try? readLine("\n", limit: 8)) == Data(), "IPC accepts empty frame")

var events: [String] = []
final class AuditGuard: TrafficProtection {
    var token: String?, active = false, rejectRemove = false
    func restoreToken(_ value: String?) { token = value }
    func apply(tunnel: String?, profile: Profile?) throws { active = true; token = "1"; events.append("protect") }
    func remove() throws {
        events.append("release")
        if rejectRemove { throw AppError.message("Simulated PF cleanup failure") }
        active = false; token = nil
    }
}
final class AuditTunnel: ManagedTunnel {
    var running = false, interface: String?, starts = 0
    func recoverJournal() {}
    func start(_ profile: Profile, physical: PhysicalNetwork, engine: String) throws {
        guard interface == nil else { throw AppError.message("Stale endpoint route from crashed engine") }
        starts += 1; running = true; interface = "utun900"; events.append("start")
    }
    func stop() throws { events.append("stop"); running = false; interface = nil }
}
final class AuditRoutes: DomainRouting {
    var running = false
    func recoverJournal() {}
    func configure(_ settings: RoutingSettings, physical: PhysicalNetwork) throws {}
    func setTunnel(_ interface: String?, dns: [String], supportsIPv6: Bool) throws { running = true }
    func stop() throws { events.append("routing-stop"); running = false }
}
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let protection = AuditGuard(), tunnel = AuditTunnel(), routes = AuditRoutes()
var healthy = true
let service = Service(Installation(uid: getuid(), cdhashes: [], engine: "unused"), protection: protection, managedTunnel: tunnel, routing: routes, physical: { PhysicalNetwork(interface: "en0", gateway: "192.168.1.1", service: "audit") }, health: { _ in healthy }, stateDirectory: directory.path, monitoring: false)
service.tick()
check(service.status.phase == .setup && !protection.active && !tunnel.running, "Unconfigured service asks for profiles instead of claiming home")
var settings = Settings(); settings.mode = .on; settings.profiles = [profile]; settings.selectedID = profile.id; settings.routing.mode = .rules
func configure() -> RPCResponse { service.handle(RPCRequest(command: "configure", settings: settings, network: nil)) }
check(configure().status.phase == .connected, "Audit fixture connects")
tunnel.running = false; events = []
let crashRecovery = service.handle(RPCRequest(command: "check", settings: nil, network: nil))
check(crashRecovery.status.phase == .connected && tunnel.starts == 2, "Crashed AWG engine cleans stale state before reconnecting")
check(events.firstIndex(of: "routing-stop").map { $0 < (events.firstIndex(of: "start") ?? -1) } == true, "AWG crash stops stale routing core before reconnecting")
protection.rejectRemove = true
let failedStop = service.handle(RPCRequest(command: "stop", settings: nil, network: nil))
check(!failedStop.ok && failedStop.error != nil && failedStop.status.phase == .error, "Stop reports cleanup failure to caller")
check(!tunnel.running && !routes.running, "Cleanup continues after PF failure")
check(service.handle(RPCRequest(command: "status", settings: nil, network: nil)).ok, "Status remains readable after cleanup failure")
protection.rejectRemove = false
check(service.handle(RPCRequest(command: "stop", settings: nil, network: nil)).status.phase == .off, "Stop retries cleanup")
var backup = profile; backup.id = UUID().uuidString; backup.name = "Backup"
settings.profiles.append(backup)
_ = configure(); events = []
_ = service.handle(RPCRequest(command: "next", settings: nil, network: nil))
check(events.firstIndex(of: "routing-stop").map { $0 < (events.firstIndex(of: "stop") ?? -1) } == true, "Manual failover stops routing core before old tunnel")
check(events.first == "protect", "Manual failover protects traffic before stopping processes")
healthy = false; _ = configure(); events = []
for _ in 0..<2 { _ = service.handle(RPCRequest(command: "check", settings: nil, network: nil)) }
check(events.firstIndex(of: "routing-stop").map { $0 < (events.firstIndex(of: "stop") ?? -1) } == true, "Automatic failover stops routing core before old tunnel")
healthy = true; _ = service.handle(RPCRequest(command: "stop", settings: nil, network: nil))

// Exercise malformed wire data without trusting the packet's lengths/pointers.
var randomState: UInt64 = 0x6175746f7475726e
for _ in 0..<5000 {
    randomState = randomState &* 6364136223846793005 &+ 1
    let length = Int(randomState % 256)
    var bytes: [UInt8] = []
    for _ in 0..<length { randomState = randomState &* 6364136223846793005 &+ 1; bytes.append(UInt8(truncatingIfNeeded: randomState >> 32)) }
    let packet = DNSPacket(Data(bytes))
    _ = try? packet.question(); _ = try? packet.answers(matching: Data(bytes)); _ = DNSPacket.failure(Data(bytes))
}
check(true, "5000 deterministic malformed DNS packets do not crash")
let loop = Data([0,1,1,0,0,1,0,0,0,0,0,0,0xc0,12,0,1,0,1])
check(rejects { _ = try DNSPacket(loop).question() }, "DNS compression pointer loop rejected")

if let path = ProcessInfo.processInfo.environment["AT_TEST_ROUTING_CORE"] {
    let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    let seed = try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("Resources/Routing/seed.json"))) as! [String:Any]
    for entry in seed["services"] as! [[String:Any]] {
        var rules = RoutingSettings(); rules.mode = .rules
        rules.rules = [RoutingRule(name:entry["name"] as! String,serviceID:entry["id"] as? String,sourcePath:entry["sourcePath"] as? String,baseDomains:entry["domains"] as! [String])]
        for ipv6 in [false,true] {
            let config = directory.appendingPathComponent("core-config.json")
            try RoutingCoreConfiguration.make(rules,physicalInterface:"en0",physicalDNS:"192.168.1.53",tunnel:"utun3",dns:"1.1.1.1",supportsIPv6:ipv6).write(to:config)
            let process = Process(); process.executableURL = URL(fileURLWithPath:path); process.arguments = ["check","-c",config.path]
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            try process.run(); process.waitUntilExit()
            check(process.terminationStatus == 0, "Bundled routing core accepts service \(entry["id"]!) IPv6=\(ipv6)")
        }
    }
}

// These run actual native subprocesses; no root, DNS or route mutations.
check((try? SystemCommand.run("/usr/bin/printf",["hello"]))?.output == "hello","System command captures normal output")
check((try? SystemCommand.run("/bin/sh",["-c","exit 7"]))?.code == 7,"System command preserves failure exit status")
let inputText = String(repeating:"bounded input\n",count:5000)
check((try? SystemCommand.run("/bin/cat",[],input:inputText))?.output == inputText,"System command simultaneously drains output and writes pipe-sized input")
let commandStarted = ContinuousTime.now()
check(rejects { _ = try SystemCommand.run("/bin/sleep",["10"],timeout:0.15) },"Hung subprocess is terminated at deadline")
check(ContinuousTime.now() - commandStarted < 2,"Hung subprocess does not delay recovery indefinitely")
check(rejects { _ = try SystemCommand.run("/usr/bin/yes",[],timeout:2,outputLimit:1024) },"Unbounded subprocess output is rejected")
check(rejects { _ = try SystemCommand.run("/bin/sh",["-c","exec 1>&- 2>&-; sleep 10"],timeout:0.15) },"Closed output does not hide a hung subprocess")
check((try? SystemCommand.run("/bin/cat",[],input:""))?.output == "","Empty stdin is closed without hanging")
check(rejects { _ = try SystemCommand.run("/missing-autoturn-command",[]) },"Missing executable reports a launch error")
let journalPath = directory.appendingPathComponent("recovery-journal.json").path
let savedJournal = Tunnel.Journal(endpoint:"198.51.100.10",gateway:"192.168.1.1",dnsKey:"State:/Network/Service/AutoTurn-test/DNS")
try JSONEncoder().encode(savedJournal).write(to:URL(fileURLWithPath:journalPath))
var failDNSRemoval = true, routeCode: Int32 = 1, routeOutput = "route: permission denied", routeDeletes = 0
func routeInfo(_ destination: String, _ gateway: String, flags: String = "UP,GATEWAY,HOST,DONE,STATIC") -> String {
    "   route to: 198.51.100.10\ndestination: " + destination + "\n    gateway: " + gateway + "\n      flags: <" + flags + ">\n"
}
let recoveryTunnel = Tunnel(journal:journalPath,command:{ _,args in
    if args[1] == "get" { return CommandResult(code:0,output:routeInfo("198.51.100.10","192.168.1.1")) }
    routeDeletes += 1; return CommandResult(code:routeCode,output:routeOutput)
},removeDNS:{ _ in if failDNSRemoval { throw AppError.message("simulated DNS failure") } })
check(rejects { try recoveryTunnel.recoverJournal() } && FileManager.default.fileExists(atPath:journalPath),"Failed DNS recovery retains journal and reports failure")
failDNSRemoval = false
check(rejects { try recoveryTunnel.stop() } && FileManager.default.fileExists(atPath:journalPath),"Nonzero route deletion exit preserves recovery journal")
routeCode = 0
check(!rejects { try recoveryTunnel.stop() } && !FileManager.default.fileExists(atPath:journalPath),"Repeated Stop completes saved route and DNS cleanup")
try JSONEncoder().encode(savedJournal).write(to:URL(fileURLWithPath:journalPath))
routeCode = 1; routeOutput = "route: writing to routing socket: not in table"
check(!rejects { try recoveryTunnel.stop() } && !FileManager.default.fileExists(atPath:journalPath),"Already removed route is an idempotent cleanup success")
try JSONEncoder().encode(Tunnel.Journal(endpoint:"invalid",gateway:"192.168.1.1",dnsKey:nil)).write(to:URL(fileURLWithPath:journalPath))
let deletesBeforeInvalid = routeDeletes
check(rejects { try recoveryTunnel.stop() } && routeDeletes == deletesBeforeInvalid,"Malformed journal cannot execute a route mutation")

// Two-phase route intent, crash recovery, synthetic DNS and PF commands all
// run against injected fakes. The only filesystem target is the test directory.
do {
    let path = directory.appendingPathComponent("transaction.json").path
    let ip = "198.51.100.10", gw = "192.168.1.1"
    var owned: String?, rejectSave: Int?, writes = 0, adds = 0, deletes = 0, dnsAdds = 0
    var failDelete = false, unreadableRoute = false
    var events: [String] = [], dnsKeys = Set<String>()
    func entry() -> Tunnel.Journal? { try? JSONDecoder().decode(Tunnel.Journal.self,from:Data(contentsOf:URL(fileURLWithPath:path))) }
    let fake = Tunnel(journal:path,command:{ _,args in
        switch args[1] {
        case "get":
            if unreadableRoute { return CommandResult(code:0,output:"unexpected format") }
            return CommandResult(code:0,output:owned.map { routeInfo(ip,$0) } ?? routeInfo("default",gw,flags:"UP,GATEWAY,STATIC"))
        case "add":
            adds += 1; events.append("add")
            check(entry()?.pending?.endpoint == ip && entry()?.endpoint == nil,"Kernel add must follow persisted intent, invisible as an owned route to older helpers")
            if owned != nil { return CommandResult(code:1,output:"File exists") }
            owned = gw
        case "delete":
            deletes += 1; events.append("delete")
            if failDelete { return CommandResult(code:1,output:"permission denied") }
            owned = nil
        default: fatalError("unexpected command")
        }
        return CommandResult(code:0,output:"")
    },removeDNS:{ dnsKeys.remove($0) },writeJournal:{ record,path in
        writes += 1
        if writes == rejectSave { throw AppError.message("fixture: journal unavailable") }
        try Tunnel.persist(record,path)
    })
    rejectSave = writes+1
    check(rejects { try fake.installEndpoint(ip,gateway:gw) } && adds == 0 && owned == nil && entry() == nil,"Failed intent leaves host routes untouched")
    owned = "192.168.1.42"; rejectSave = nil
    check(rejects { try fake.installEndpoint(ip,gateway:gw) } && owned == "192.168.1.42" && deletes == 0 && entry() == nil,"EEXIST must not claim or delete another route")
    owned = nil; rejectSave = writes+2
    check(rejects { try fake.installEndpoint(ip,gateway:gw) } && owned == nil && deletes == 1 && entry() == nil,"Failure to confirm successful add rolls back only our route")
    rejectSave = writes+2; failDelete = true
    check(rejects { try fake.installEndpoint(ip,gateway:gw) } && owned == gw && entry()?.pending != nil,"Failed rollback keeps recovery intent")
    rejectSave = nil; failDelete = false
    try fake.stop()
    check(owned == nil && entry() == nil,"Stop retries in-memory ownership after an I/O failure")
    try fake.installEndpoint(ip,gateway:gw)
    let perms = try FileManager.default.attributesOfItem(atPath:path)[.posixPermissions] as? NSNumber
    check(entry()?.endpoint == ip && entry()?.pending == nil && perms?.intValue == 0o600,"Confirmed route journal is private")
    rejectSave = writes+1
    check(rejects { try fake.installDNS { dnsKeys.insert($0); dnsAdds += 1 } } && dnsAdds == 0 && entry()?.dnsKey == nil && entry()?.endpoint == ip,"Failed DNS intent leaves original route journal intact and doesn't add DNS")
    rejectSave = nil
    try fake.installDNS { key in
        check(entry()?.dnsKey == key && entry()?.endpoint == ip,"DNS mutation preceded by complete committed journal")
        dnsKeys.insert(key); dnsAdds += 1
    }
    owned = "192.168.1.42"
    let before = deletes
    try fake.stop()
    check(dnsKeys.isEmpty && deletes == before && owned == "192.168.1.42" && entry() == nil,"Stop does not delete a replacement route with different gateway")

    try Tunnel.persist(Tunnel.Journal(endpoint:nil,gateway:nil,dnsKey:nil,pending:.init(endpoint:ip,gateway:gw)),path)
    owned = gw
    check(rejects { try fake.recoverJournal() } && deletes == before && entry()?.pending != nil,"Unknown ownership after interrupted add is reported; matching route is not deleted")
    owned = nil
    try fake.recoverJournal()
    check(entry() == nil && deletes == before,"Interrupted intent with no matching host route clears idempotently")
    try Tunnel.persist(Tunnel.Journal(endpoint:ip,gateway:gw,dnsKey:nil),path)
    unreadableRoute = true
    check(rejects { try fake.recoverJournal() } && deletes == before && entry() != nil,"Unreadable route state is not treated as absence/permission to delete")
    unreadableRoute = false; try fake.recoverJournal()
    try Tunnel.persist(Tunnel.Journal(endpoint:ip,gateway:nil,dnsKey:"State:/Network/Service/AutoTurn-test/DNS"),path)
    dnsKeys.insert("State:/Network/Service/AutoTurn-test/DNS")
    check(rejects { try fake.recoverJournal() } && !dnsKeys.isEmpty && entry() != nil,"Validate the entire journal before touching even a valid DNS key")
    check(rejects { try Tunnel.persist(Tunnel.Journal(endpoint:ip,gateway:gw,dnsKey:nil),directory.appendingPathComponent("no-subdirectory/journal.json").path) },"Real write failure from an absent parent directory propagates")
}
do {
    var loads = 0, kills4 = 0, kills6 = 0, fail6 = false, failRemove = false
    var missingAnchor = false, failRead = false, enables = 0, releases = 0
    let guardPF = TrafficGuard { args,_ in
        if args == ["-sr"] {
            if failRead { throw AppError.message("fixture: PF read failure") }
            return missingAnchor ? "pass all" : "anchor \"com.apple/*\""
        }
        if args == ["-E"] { enables += 1; return "Token : 42" }
        if args.first == "-X" { releases += 1 }
        if args.contains("-f") { loads += 1 }
        if args.contains("-F") && failRemove { throw AppError.message("fixture: uncertain flush") }
        if args == ["-k","0.0.0.0/0"] { kills4 += 1 }
        if args == ["-k","::/0"] { kills6 += 1; if fail6 { throw AppError.message("fixture: partial state purge") } }
        return ""
    }
    let uplink = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"test")
    try guardPF.configureEndpointDNS(["192.0.2.54","192.0.2.53"],physical:uplink)
    try guardPF.apply(tunnel:nil,profile:nil)
    try guardPF.configureEndpointDNS(["192.0.2.53","192.0.2.54","192.0.2.53"],physical:uplink)
    try guardPF.apply(tunnel:nil,profile:nil)
    check(loads == 1 && kills4 == 1 && kills6 == 1,"Equivalent DNS allow sets do not evict other connections again")
    try guardPF.configureEndpointDNS([],physical:uplink); fail6 = true
    check(rejects { try guardPF.apply(tunnel:nil,profile:nil) } && !guardPF.active,"Partial purge cannot report confirmed fail-closed state")
    fail6 = false
    try guardPF.configureEndpointDNS(["192.0.2.53","192.0.2.54"],physical:uplink)
    try guardPF.apply(tunnel:nil,profile:nil)
    check(guardPF.active && loads == 3 && kills4 == 3 && kills6 == 3,"Previous policy after a partial transition reinstalls and purges both families")
    failRemove = true
    check(rejects { try guardPF.remove() } && !guardPF.active,"An uncertain release cannot be advertised as active protection")
    try guardPF.apply(tunnel:nil,profile:nil)
    check(guardPF.active && loads == 4,"Reapply after failed removal must not skip the anchor load")
    missingAnchor = true
    check(rejects { try guardPF.apply(tunnel:nil,profile:nil) } && !guardPF.active,"An absent system anchor cannot be reported as confirmed protection")
    check(loads == 4 && enables == 1 && releases == 0,"Missing anchor must not mutate root PF rules or release the active reference")
    missingAnchor = false
    try guardPF.apply(tunnel:nil,profile:nil)
    check(guardPF.active && loads == 5 && kills4 == 5 && kills6 == 5,"Recovery after anchor loss must reinstall the guard and purge stale states")
    failRead = true
    check(rejects { try guardPF.apply(tunnel:nil,profile:nil) } && !guardPF.active,"Unreadable PF rules cannot be reported as confirmed protection")
    failRead = false
    try guardPF.apply(tunnel:nil,profile:nil)
    check(guardPF.active && loads == 6 && kills4 == 6 && kills6 == 6 && enables == 1 && releases == 0,"Recovery after read failure reinstalls protection without releasing PF reference")
    try guardPF.apply(tunnel:nil,profile:nil)
    check(loads == 6 && kills4 == 6 && kills6 == 6,"Verified identical rule application still avoids global purge")
}

// PF policy regression: local TCP must not depend on floating state tracking
// and SYN-only matching (Darwin PF default), and the stateless pass must never
// match a physical interface, tunnel, or blanket Internet egress.
do {
    var loaded = ""
    let pf = TrafficGuard { args,input in
        if args == ["-sr"] { return "anchor \"com.apple/*\"" }
        if args == ["-E"] { return "Token : 42" }
        if args == ["-a",TrafficGuard.anchor,"-f","-"] { loaded = input ?? "" }
        return ""
    }
    let local = "pass quick on lo0 all no state"
    let dnsBlock = "block drop out quick proto { tcp udp } to any port { 53 853 }"
    let required = [
        "pass out quick inet proto udp from any port 68 to any port 67",
        "pass out quick inet6 proto udp from any port 546 to any port 547",
        "pass out quick inet6 proto icmp6 icmp6-type { routersol, neighbrsol, neighbradv }",
        "block drop out quick all"
    ]
    func lines() -> [String] { loaded.split(separator:"\n").map(String.init) }
    try pf.apply(tunnel:nil,profile:nil)
    check(lines() == [local,dnsBlock] + required,"Bootstrap PF policy opens only stateless lo0 in both directions and keeps every other guard rule")
    var resolvedProfile = profile; resolvedProfile.resolvedIP = "198.51.100.10"
    let vpnEndpoint = "pass out quick inet proto udp to 198.51.100.10 port 51820 keep state"
    try pf.apply(tunnel:"utun88",profile:resolvedProfile)
    check(lines() == [local,"pass out quick on utun88 all",vpnEndpoint,dnsBlock] + required,
          "Full VPN keeps physical DNS/default drop and endpoint/tunnel exceptions; no stateless non-lo0 pass")
    let uplink = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"test")
    try pf.configureEndpointDNS(["192.0.2.53"],physical:uplink)
    try pf.apply(tunnel:nil,profile:nil)
    check(lines() == [local,"pass out quick on en0 inet proto { tcp udp } to 192.0.2.53 port 443 user root keep state",dnsBlock] + required,
          "Local pass does not broaden the physical endpoint-resolution exception")
    try pf.configureEndpointDNS([],physical:uplink)
    var routing = RoutingSettings(); routing.mode = .rules
    try pf.configureRouting(routing,physical:uplink)
    try pf.setRoutingInterface("utun99")
    try pf.apply(tunnel:"utun88",profile:resolvedProfile)
    check(lines() == [local,"pass out quick on utun99 all","pass out quick on utun88 all",vpnEndpoint,dnsBlock,
                      "pass out quick on en0 proto { tcp udp } user root keep state"] + required,
          "Selective routing keeps root-only egress and DNS blocks; local exception never matches en0 or utun")
}

print("Audit: \(checks) checks, \(failures) failures. No system network or Keychain changes.")
if failures > 0 { exit(1) }

// Privacy regressions exercise actual DNS packets with observable upstream
// calls, independent of the current Wi-Fi or any installed root service.
func privacyQuery(_ host: String, type: UInt16 = 1) -> Data {
    var query = Data([0x12,0x34,1,0,0,1,0,0,0,0,0,0])
    for label in host.split(separator:".") { query.append(UInt8(label.utf8.count)); query.append(contentsOf:label.utf8) }
    query.append(contentsOf:[0,UInt8(type >> 8),UInt8(type & 255),0,1]); return query
}
var privacyRouting = RoutingSettings(); privacyRouting.mode = .rules
privacyRouting.rules = [RoutingRule(name:"Protected",domains:["private.example"],ipRanges:["203.0.113.0/24"])]
var dnsCalls: [(String,String)] = []
var primaryDNSFails = false
var revokeDuringQuery = false
var privacyDNS: SecureDNSManager!
privacyDNS = SecureDNSManager(networking:false,exchangeHTTPS:{ query,url,ip,iface in
    dnsCalls.append((ip,iface))
    if revokeDuringQuery { privacyDNS.setTunnel(nil) }
    if primaryDNSFails && ip == "1.1.1.1" { throw AppError.message("Fixture provider unavailable") }
    return endpointDNSReply(query,[192,0,2,10])
})
privacyDNS.configure(routing:privacyRouting,dns:DNSSettings(),physical:"en0")
try privacyDNS.start()
check(rejects { _ = try privacyDNS.resolve(privacyQuery("api.private.example")) },"Protected DNS escaped while VPN was unavailable")
check(dnsCalls.isEmpty,"Protected DNS contacted a direct upstream before VPN")
_ = try privacyDNS.resolve(privacyQuery("public.example"))
check(dnsCalls.map { $0.1 } == ["en0"],"Ordinary DNS fallback failed to use the physical interface")
privacyDNS.setTunnel("utun123",dns:["10.0.0.1"]); dnsCalls = []; primaryDNSFails = true
_ = try privacyDNS.resolve(privacyQuery("api.private.example"))
check(dnsCalls.map { $0.0 } == ["1.1.1.1","9.9.9.9"] && dnsCalls.allSatisfy { $0.1 == "utun123" },"DNS provider failover escaped the active VPN")
privacyDNS.setTunnel(nil); dnsCalls = []
check(rejects { _ = try privacyDNS.resolve(privacyQuery("api.private.example",type:65)) } && dnsCalls.isEmpty,"Protected HTTPS-record query escaped during profile change")
_ = try privacyDNS.resolve(privacyQuery("public.example"))
check(dnsCalls.allSatisfy { $0.1 == "en0" },"Direct sites lost encrypted DNS during profile change")
privacyDNS.setTunnel("utun124"); dnsCalls = []; primaryDNSFails = false
_ = try privacyDNS.resolve(privacyQuery("api.private.example"))
check(dnsCalls.map { $0.1 } == ["utun124"],"Protected DNS reused the previous profile interface")
revokeDuringQuery = true; dnsCalls = []
check(rejects { _ = try privacyDNS.resolve(privacyQuery("revoked.private.example")) },"An old-profile DNS response survived a profile switch")
check(dnsCalls.count == 1,"Revoked DNS request tried another upstream after profile switch")
revokeDuringQuery = false
privacyDNS.configure(routing:RoutingSettings(),dns:DNSSettings(),physical:"en0"); dnsCalls = []
check(rejects { _ = try privacyDNS.resolve(privacyQuery("public.example")) } && dnsCalls.isEmpty,"Full VPN mode used direct DNS fallback")
privacyDNS.stop()
check(rejects { _ = try privacyDNS.resolve(privacyQuery("public.example")) },"Stopped resolver accepted a query")
var profileOnlyDNS = DNSSettings(); profileOnlyDNS.providers = [.profile]
check(rejects { _ = try profileOnlyDNS.validated() },"DNS settings allowed an impossible profile-only bootstrap")
var unsafeDNS = DNSSettings(); unsafeDNS.providers = [.custom]; unsafeDNS.customURL = "http://dns.example/dns-query"; unsafeDNS.customIP = "192.0.2.1"
check(rejects { _ = try unsafeDNS.validated() },"Unencrypted custom DNS accepted")
unsafeDNS.customURL = "https://dns.example/dns-query"; unsafeDNS.customIP = "127.0.0.1"
check(rejects { _ = try unsafeDNS.validated() },"Loopback custom DoH bootstrap accepted")
let legacySettings = try JSONDecoder().decode(Settings.self,from:Data("{}".utf8))
check(legacySettings.dns == DNSSettings(),"Old saved settings did not acquire protected DNS defaults")
print("\(checks) audit checks including protected DNS, encrypted fallback, provider order and profile-switch revocation; failures=\(failures)")
if failures > 0 { exit(1) }

// Real UDP/TCP listener round trips on an unprivileged loopback port.
let listenerPort = UInt16(44000 + Int(getpid()) % 16000)
let listener = RoutingDNSProxy(listenPort:listenerPort)
listener.resolver = { _,query,_ in endpointDNSReply(query,[192,0,2,42]) }
try listener.start(upstream:"127.0.0.1",interface:"lo0") { _,_ in }
do {
    defer { listener.stop() }
    for tcp in [false,true] {
        let query = privacyQuery("listener.example")
        let reply = try RoutingDNSProxy.exchange(query,upstream:"127.0.0.1",interface:"lo0",tcp:tcp,port:listenerPort)
        check(try DNSPacket(reply).answers(matching:query).contains { $0.ip == "192.0.2.42" },"Loopback protected DNS \(tcp ? "TCP" : "UDP") round trip failed")
    }
}
print("\(checks) audit checks including native UDP/TCP DNS listener; failures=\(failures)")
if failures > 0 { exit(1) }

var dnsCacheClock: TimeInterval = 1000
var cacheUpstreamCalls = 0
let cacheDNS = SecureDNSManager(networking:false,clock:{dnsCacheClock},exchangeHTTPS:{ query,_,_,_ in
 cacheUpstreamCalls += 1
 return endpointDNSReply(query,[192,0,2,42])
})
cacheDNS.configure(routing:privacyRouting,dns:DNSSettings(),physical:"en0");try cacheDNS.start();cacheDNS.setTunnel("utun123")
let cacheQuery = privacyQuery("cache.private.example")
_ = try cacheDNS.resolve(cacheQuery)
dnsCacheClock += 7
var secondCacheQuery = cacheQuery;secondCacheQuery[0] = 0xab;secondCacheQuery[1] = 0xcd
let cachedReply = try cacheDNS.resolve(secondCacheQuery)
check(cacheUpstreamCalls == 1 && cachedReply.prefix(2) == secondCacheQuery.prefix(2),"DNS cache did not reuse a reply with the caller's ID")
check(try DNSPacket(cachedReply).answers(matching:secondCacheQuery).first?.ttl == 53,"DNS cache did not age TTLs")
cacheDNS.setTunnel(nil)
check(rejects { _ = try cacheDNS.resolve(cacheQuery) } && cacheUpstreamCalls == 1,"VPN cache was served to a protected name after disconnect")
cacheDNS.setTunnel("utun124");_ = try cacheDNS.resolve(cacheQuery)
check(cacheUpstreamCalls == 2,"New VPN profile reused the previous profile's DNS cache")
dnsCacheClock += 61;_ = try cacheDNS.resolve(cacheQuery)
check(cacheUpstreamCalls == 3,"Expired DNS response remained in cache")
cacheDNS.stop()
print("\(checks) audit checks including generation-scoped DNS cache, TTL aging and profile isolation; failures=\(failures)")
if failures > 0 { exit(1) }
