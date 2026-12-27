import Foundation
var passed = 0
func check(_ value:Bool,_ message:String) { guard value else { fatalError(message) }; passed += 1 }
var operations: [String] = []
final class GuardFake: TrafficProtection {
 var token:String?; var active = false; var failRelease = false
 var endpointDNS: [String] = [], allowedEndpoints: [String] = []
 func configureEndpointDNS(_ servers:[String],physical:PhysicalNetwork) throws { endpointDNS = servers }
 func restoreToken(_ value:String?) { token = value }
 func apply(tunnel:String?,profile:Profile?) throws { active = true; token = "1"; operations.append("protect"); if let ip = profile?.resolvedIP { allowedEndpoints.append(ip) } }
 func remove() throws { operations.append("release"); active = false; if failRelease { throw AppError.message("Release failure") }; token = nil }
}
final class TunnelFake: ManagedTunnel {
 var running = false; var interface:String?; var starts = 0
 var startedEndpoints: [String?] = []
 func recoverJournal() {}
 func start(_ profile:Profile,physical:PhysicalNetwork,engine:String) throws { starts += 1; running = true; interface = "utun900"; operations.append("start"); startedEndpoints.append(profile.resolvedIP) }
 func stop() throws { operations.append("stop"); running = false; interface = nil }
}
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:directory) }
var physical = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"test")
final class RoutingFake: DomainRouting {
 var configured: RoutingSettings?, stops = 0, rejectStart = false, tunnelChecks = 0
 func configure(_ settings:RoutingSettings,physical:PhysicalNetwork) throws { configured = settings }
 func setTunnel(_ interface:String?,dns:[String],supportsIPv6:Bool) throws {
  tunnelChecks += 1
  check(protection.active,"Routing core started before protection")
  check(!supportsIPv6,"IPv4-only profile advertised IPv6 to routing core")
  if rejectStart && configured?.mode == .rules { throw AppError.message("Test core failure") }
 }
 func stop() throws { stops += 1; configured = nil }
 func recoverJournal() {}
}
let protection = GuardFake(), tunnel = TunnelFake(), routing = RoutingFake()
let service = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:protection,managedTunnel:tunnel,routing:routing,physical:{physical},health:{_ in true},stateDirectory:directory.path,monitoring:false)
let key = Data(repeating:7,count:32).base64EncodedString()
let profile = try Profile.parse("[Interface]\nPrivateKey=\(key)\nAddress=10.0.0.2/32\nDNS=1.1.1.1\n[Peer]\nPublicKey=\(key)\nEndpoint=198.51.100.10:1234\nAllowedIPs=0.0.0.0/0\n",name:"Test")
var settings = Settings(); settings.profiles = [profile]; settings.selectedID = profile.id; settings.homeSSIDs = ["home"]
func network(_ ssid:String) -> NetworkObservation { NetworkObservation(available:true,interface:physical.interface,ssid:ssid,gateway:physical.gateway) }
func configure(_ mode:Mode,_ ssid:String) -> RPCResponse { settings.mode = mode; return service.handle(RPCRequest(command:"configure",settings:settings,network:network(ssid))) }
var response = configure(.auto,"home")
check(response.ok && response.status.phase == .home,"Fresh home observation ignored by configure")
check(!protection.active && !tunnel.running && tunnel.starts == 0,"Home configuration started VPN unnecessarily")
for _ in 0..<6 { service.physicalNetworkChanged() }
check(service.status.phase == .home && tunnel.starts == 0,"VPN-generated path events invalidated home SSID")
response = configure(.on,"home")
check(response.ok && response.status.phase == .connected && tunnel.running && protection.active,"Manual on did not override home")
operations = []; response = configure(.auto,"home")
check(response.ok && response.status.phase == .home && !tunnel.running && !protection.active,"On-to-home left tunnel or guard")
check(operations == ["release","stop"],"PF release must precede engine shutdown")
_ = configure(.on,"home"); operations = []
response = service.handle(RPCRequest(command:"stop",settings:nil,network:nil))
check(response.ok && response.status.phase == .off && !protection.active && !tunnel.running,"Stop left protection or tunnel")
for _ in 0..<6 { service.physicalNetworkChanged() }
check(service.status.phase == .off && !tunnel.running && !protection.active,"Path events restarted manually disabled VPN")
response = configure(.auto,"cafe")
check(response.status.phase == .connected && protection.active && tunnel.running,"Outside-home policy lost")
physical.gateway = "192.168.2.1"; service.physicalNetworkChanged()
check(protection.active && tunnel.running,"Physical network change disabled required protection")
response = configure(.auto,"home")
check(response.status.phase == .home && !protection.active,"Fresh home after gateway change ignored")
_ = configure(.on,"home"); protection.failRelease = true; response = configure(.off,"home")
check(response.status.phase == .error && !response.status.guardActive && !tunnel.running,"Cleanup failure swallowed or engine left running")
protection.failRelease = false; service.tick()
check(service.status.phase == .off && protection.token == nil,"Cleanup retry did not release token")
settings.routing.mode = .rules
settings.routing.rules = [RoutingRule(name:"YouTube",domains:["youtube.com"])]
response = configure(.auto,"cafe")
check(response.ok && routing.configured?.mode == .rules,"DNS routing not configured outside home")
response = configure(.auto,"home")
check(response.ok && routing.configured == nil && !tunnel.running && !protection.active,"Home left DNS routing running")
response = configure(.on,"home")
check(response.ok && routing.configured?.mode == .rules,"Manual on did not configure routing")
let checksBeforeIdleTick = routing.tunnelChecks
service.nextCheck = Date().addingTimeInterval(60)
service.tick()
check(routing.tunnelChecks > checksBeforeIdleTick,"Core recovery waited for the VPN health timer")
check(protection.active && tunnel.running,"Idle core check lost VPN protection")
response = configure(.off,"home")
check(response.ok && routing.configured == nil,"Manual off left domain routing running")
routing.rejectStart = true
response = configure(.on,"home")
check(!response.ok || response.status.phase == .error,"Routing core startup failure was hidden")
check(response.status.guardActive,"Routing core failure opened direct traffic")
response = configure(.off,"home")
check(response.status.phase == .off && !protection.active && !tunnel.running,"Off failed after routing core startup error")
routing.rejectStart = false
response = configure(.on,"home")
let startCount = tunnel.starts
settings.routing.databaseUpdatedAt = Date()
response = configure(.on,"home")
check(response.status.phase == .connected && tunnel.starts == startCount,"Database timestamp restarted the VPN")
settings.routing.rules[0].domains.append("googlevideo.com")
response = configure(.on,"home")
check(response.status.phase == .connected && tunnel.starts == startCount + 1,"Changed routing rules were not applied")
_ = configure(.off,"home")
print("\(passed) service transition checks passed: startup at home, VPN path events, on/auto/off, gateway changes, cleanup ordering and retries. No system network changes.")

response = configure(.on,"external")
response = service.handle(RPCRequest(command:"recover",settings:nil,network:nil))
check(response.ok && response.status.phase == .off && !protection.active && !tunnel.running,"Emergency recovery did not release network")
check(service.settings.mode == .off && service.settings.profiles.count == 1 && !service.settings.routing.rules.isEmpty,"Emergency recovery lost profiles or routing rules")
let matches = OwnedProcessRecovery.candidates("111 0 /Library/Application Support/AutoTurn/routing-core run -c /Library/Application Support/AutoTurn/routing-core.json\n112 501 /Library/Application Support/AutoTurn/amneziawg-go -f utun\n113 0 /tmp/routing-core run -c /tmp/config\n114 0 /Library/Application Support/AutoTurn/amneziawg-go -f utun\n")
check(Set(matches.keys) == Set([Int32(111),Int32(114)]),"Recovery identified another user's or unrelated process")
response = service.handle(RPCRequest(command:"recover",settings:nil,network:nil))
check(response.ok && response.status.phase == .off,"Repeated emergency recovery failed")
print("\(passed) checks including emergency recovery and owned-process selection passed")

// Deterministic lease, sleep-sized gaps, cleanup and retry regressions. No waits
// or real PF/routes/Keychain access; the service clock is supplied by the test.
final class LeaseRoutes: DomainRouting {
 var failStop = false, stops = 0
 func configure(_ settings: RoutingSettings, physical: PhysicalNetwork) throws {}
 func setTunnel(_ interface: String?, dns: [String], supportsIPv6: Bool) throws {}
 func recoverJournal() {}
 func stop() throws { stops += 1; if failStop { throw AppError.message("DNS cleanup failed") } }
}
var clock = Date(timeIntervalSince1970:1_800_000_000)
var leasePhysical = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"lease-test")
let leaseGuard = GuardFake(), leaseTunnel = TunnelFake(), leaseRoutes = LeaseRoutes()
var healthy = true, probes = 0, ownedRecoveryFails = false
let leaseDirectory = directory.appendingPathComponent("lease")
try FileManager.default.createDirectory(at:leaseDirectory,withIntermediateDirectories:true)
let leaseService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:leaseGuard,managedTunnel:leaseTunnel,routing:leaseRoutes,physical:{leasePhysical},health:{_ in probes += 1; return healthy},stateDirectory:leaseDirectory.path,monitoring:false,now:{clock},continuousNow:{clock.timeIntervalSince1970},recoverProcesses:{ if ownedRecoveryFails { throw AppError.message("Owned process still running") } })
var leaseSettings = settings; leaseSettings.mode = .auto
func leaseSample(_ ssid:String?, at date:Date? = nil) -> NetworkObservation {
 NetworkObservation(available:true,interface:leasePhysical.interface,ssid:ssid,gateway:leasePhysical.gateway,sampledAt:date ?? clock)
}
func leaseNetwork(_ sample:NetworkObservation) -> RPCResponse { leaseService.handle(RPCRequest(command:"network",settings:nil,network:sample)) }
_ = leaseService.handle(RPCRequest(command:"configure",settings:leaseSettings,network:leaseSample("home")))
clock += 3
check(leaseNetwork(leaseSample(nil)).status.phase == .home && !leaseGuard.active,"One nil SSID immediately blocked home internet")
clock += 3
check(leaseNetwork(leaseSample("cafe")).status.phase == .connected,"A known external SSID retained home trust")
let probesBeforePath = probes
for _ in 0..<10 { leaseService.physicalNetworkChanged() }
check(probes == probesBeforePath,"VPN path notifications defeated health-check backoff")
_ = leaseNetwork(leaseSample("home")); clock += 21
check(leaseNetwork(leaseSample(nil)).status.phase != .home && leaseGuard.active,"Nil samples extended home trust indefinitely")
_ = leaseNetwork(leaseSample("home")); clock += 21
let delayedReply = leaseNetwork(leaseSample("home",at:clock.addingTimeInterval(-21)))
check(delayedReply.status.phase != .home,"Delayed queued home sample acquired a fresh lease")
_ = leaseNetwork(leaseSample("home")); clock += 1
_ = leaseNetwork(leaseSample("cafe"))
check(leaseNetwork(leaseSample("home",at:clock.addingTimeInterval(-0.5))).status.phase != .home,"Out-of-order home sample replaced newer external sample")
check(leaseNetwork(leaseSample("home",at:clock.addingTimeInterval(60))).status.phase != .home,"Future timestamp extended home trust")
_ = leaseNetwork(leaseSample("home")); leasePhysical.gateway = "192.168.2.1"
leaseService.physicalNetworkChanged()
check(leaseService.status.phase != .home && leaseGuard.active,"Gateway change retained a cached home SSID")
_ = leaseNetwork(leaseSample("home")); leasePhysical = PhysicalNetwork()
leaseService.physicalNetworkChanged()
check(leaseService.status.phase == .waiting && leaseGuard.active,"Physical disconnect retained direct home access")
leasePhysical = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"lease-test")
_ = leaseNetwork(leaseSample("cafe")); leaseRoutes.failStop = true
check(leaseNetwork(leaseSample("home")).status.phase == .error,"Routing cleanup failure was hidden")
let failedStops = leaseRoutes.stops; leaseRoutes.failStop = false; leaseService.tick()
check(leaseService.status.phase == .home && leaseRoutes.stops == failedStops+1,"Home failed to retry routing cleanup after guard and AWG stopped")
leaseService.startupRecoveryError = AppError.message("Simulated startup recovery error")
ownedRecoveryFails = true
check(leaseService.handle(RPCRequest(command:"stop",settings:nil,network:nil)).status.phase == .error,"Off hid an orphaned process recovery failure")
ownedRecoveryFails = false
check(leaseService.handle(RPCRequest(command:"stop",settings:nil,network:nil)).status.phase == .off,"Startup error prevented explicit Off")
leaseService.startupRecoveryError = nil
leaseSettings.mode = .on; healthy = false
_ = leaseService.handle(RPCRequest(command:"configure",settings:leaseSettings,network:leaseSample("cafe")))
for _ in 0..<2 { _ = leaseService.handle(RPCRequest(command:"check",settings:nil,network:nil)) }
let startsBeforeRetry = leaseTunnel.starts
leaseService.tick()
check(leaseTunnel.starts == startsBeforeRetry,"Single-profile retry skipped its backoff")
clock += 31; leaseService.tick()
check(leaseTunnel.starts == startsBeforeRetry+1 && leaseGuard.active,"Single-profile retry never recreated the unresponsive tunnel")
healthy = true; clock += 11; leaseService.tick()
check(leaseService.status.phase == .connected,"Single-profile retry did not recover")
let restoredService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:GuardFake(),managedTunnel:TunnelFake(),routing:LeaseRoutes(),physical:{leasePhysical},health:{_ in true},stateDirectory:leaseDirectory.path,monitoring:false,now:{clock})
check(restoredService.status.events.contains { $0.contains("повторные проверки") },"Restart discarded the failure history")
check(restoredService.status.events.count <= 100,"Persistent history grew beyond the diagnostic limit")
let permissions = try FileManager.default.attributesOfItem(atPath:leaseDirectory.appendingPathComponent("events.json").path)[.posixPermissions] as? NSNumber
check(permissions?.intValue == 0o600,"Persistent diagnostic events are not private")
_ = leaseService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) checks including home lease expiry, transient nil SSID, delayed samples, cleanup retries, single-profile reconnect and persistent history passed")

// Sleep advances the continuous clock even when the wall clock is corrected.
var wallClock = Date(timeIntervalSince1970:1_800_000_000), elapsedClock: TimeInterval = 1000
let wakeGuard = GuardFake(), wakeTunnel = TunnelFake()
let wakeService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:wakeGuard,managedTunnel:wakeTunnel,routing:LeaseRoutes(),physical:{leasePhysical},health:{_ in true},stateDirectory:directory.path,monitoring:false,now:{wallClock},continuousNow:{elapsedClock})
var wakeSettings = leaseSettings; wakeSettings.mode = .auto
func wakeSample(_ ssid:String?, age:TimeInterval = 0) -> NetworkObservation {
 NetworkObservation(available:true,interface:leasePhysical.interface,ssid:ssid,gateway:leasePhysical.gateway,sampledAt:wallClock.addingTimeInterval(-age),sampledContinuouslyAt:elapsedClock-age)
}
_ = wakeService.handle(RPCRequest(command:"configure",settings:wakeSettings,network:wakeSample("home")))
elapsedClock += 600; wallClock -= 3600; wakeService.tick()
check(wakeService.status.phase != .home && wakeGuard.active,"Clock rollback after sleep extended old home trust")
_ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample("home")))
check(wakeService.status.phase == .home && !wakeGuard.active,"Fresh home after clock rollback was rejected")
elapsedClock += 21 // Wall time stays still, as it can when corrected after sleep.
wakeService.tick()
check(wakeService.status.phase != .home && wakeGuard.active,"Lease expiry depended on wall-clock progress")
_ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample("home",age:600)))
check(wakeService.status.phase != .home,"Pre-sleep sample reacquired home trust")
_ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample("home")))
elapsedClock += 3; wallClock += 3
_ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample(nil)))
let deadlineAfterNil = wakeService.nextCheck
for _ in 0..<20 {
 _ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample("cafe",age:30)))
}
check(wakeService.status.phase == .home && wakeService.nextCheck == deadlineAfterNil,"Rejected events changed home policy or retry deadline")
// Unknown SSID must neither extend home trust nor defeat a retry backoff.
healthy = false; leaseSettings.mode = .on
_ = leaseService.handle(RPCRequest(command:"configure",settings:leaseSettings,network:leaseSample("cafe")))
let scheduledProbe = leaseService.nextCheck, probesAtBackoff = probes
_ = leaseNetwork(leaseSample(nil))
_ = leaseNetwork(leaseSample("cafe"))
_ = leaseNetwork(leaseSample("home",at:clock.addingTimeInterval(-30)))
check(probes == probesAtBackoff && leaseService.nextCheck == scheduledProbe,"Transient or rejected SSID samples defeated health backoff")
_ = leaseService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
_ = wakeService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) checks including continuous sleep lease, clock rollback and rejected-observation backoff passed")

// Cross every mode/routing/link state with every other state. These are service
// transitions with the production decision code, not separate policy replicas.
let matrixGuard = GuardFake(), matrixTunnel = TunnelFake(), matrixRoutes = LeaseRoutes()
var matrixPhysical = PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"matrix")
let matrixService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:matrixGuard,managedTunnel:matrixTunnel,routing:matrixRoutes,physical:{matrixPhysical},health:{_ in true},stateDirectory:directory.path,monitoring:false,now:{clock},continuousNow:{clock.timeIntervalSince1970})
let modes: [Mode] = [.auto,.on,.off]
let routingModes: [RoutingMode] = [.all,.rules]
let links: [String?] = ["home","cafe",nil,"offline"]
var matrixTransitions = 0
func applyMatrix(_ mode:Mode,_ route:RoutingMode,_ link:String?) {
 clock += 1
 matrixPhysical = link == "offline" ? PhysicalNetwork() : PhysicalNetwork(interface:"en0",gateway:"192.168.1.1",service:"matrix")
 var candidate = settings; candidate.mode = mode; candidate.routing.mode = route
 let sample = NetworkObservation(available:matrixPhysical.available,interface:matrixPhysical.interface,ssid:link == "offline" ? nil : link,gateway:matrixPhysical.gateway,sampledAt:clock,sampledContinuouslyAt:clock.timeIntervalSince1970)
 let reply = matrixService.handle(RPCRequest(command:"configure",settings:candidate,network:sample))
 check(reply.ok,"Matrix transition returned an unexpected error")
 if mode == .off || (mode == .auto && link == "home") {
  check(!matrixGuard.active && !matrixTunnel.running && reply.status.phase == (mode == .off ? .off : .home),"Matrix direct transition left VPN or protection active")
 } else if link == "offline" {
  check(matrixGuard.active && reply.status.phase == .waiting,"Matrix disconnected transition lost protection")
 } else if mode == .on || link == "cafe" {
  check(matrixGuard.active && matrixTunnel.running && reply.status.phase == .connected,"Matrix VPN transition failed to connect under protection")
 } else {
  check((reply.status.phase == .home && !matrixGuard.active && !matrixTunnel.running) || (reply.status.phase == .connected && matrixGuard.active && matrixTunnel.running),"Matrix unknown SSID produced inconsistent status")
 }
 matrixTransitions += 1
}
for firstMode in modes { for firstRoute in routingModes { for firstLink in links {
 for secondMode in modes { for secondRoute in routingModes { for secondLink in links {
  applyMatrix(firstMode,firstRoute,firstLink)
  applyMatrix(secondMode,secondRoute,secondLink)
 } } }
} } }
_ = matrixService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) service checks passed, including \(matrixTransitions) mode/routing/link transitions")

// Model a health probe that stays in flight across Home/Off/profile replacement.
// The callback is explicitly delivered later, then the production queue drains.
var asyncCompletions: [(Bool) -> Void] = []
let asyncGuard = GuardFake(), asyncTunnel = TunnelFake()
let asyncService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:asyncGuard,managedTunnel:asyncTunnel,routing:LeaseRoutes(),physical:{leasePhysical},asyncHealth:{ _,_,done in asyncCompletions.append(done) },stateDirectory:directory.path,monitoring:false,now:{clock},continuousNow:{clock.timeIntervalSince1970})
var asyncSettings = settings; asyncSettings.mode = .on
func asyncConfigure(_ mode:Mode) -> RPCResponse {
 asyncSettings.mode = mode
 return asyncService.handle(RPCRequest(command:"configure",settings:asyncSettings,network:leaseSample("home")))
}
check(asyncConfigure(.on).status.phase == .connecting && asyncCompletions.count == 1,"Asynchronous health blocked initial configure")
_ = asyncConfigure(.on)
asyncService.tick(); asyncService.tick()
check(asyncCompletions.count == 1,"Concurrent duplicate health probes were started")
check(asyncConfigure(.auto).status.phase == .home && !asyncGuard.active,"Pending health probe delayed a fresh home observation")
asyncCompletions[0](true); asyncService.queue.sync {}
check(asyncService.status.phase == .home && !asyncGuard.active,"Late success revived VPN after Home")
_ = asyncConfigure(.on)
check(asyncService.handle(RPCRequest(command:"stop",settings:nil,network:nil)).status.phase == .off,"Pending health probe delayed Stop")
asyncCompletions[1](false); asyncService.queue.sync {}
check(asyncService.status.phase == .off && !asyncGuard.active,"Late failure changed Off into recovery")
_ = asyncConfigure(.on)
let oldCompletion = asyncCompletions.last!
asyncSettings.selectedID = nil
_ = asyncConfigure(.on)
oldCompletion(false); asyncService.queue.sync {}
check(asyncService.status.phase == .connecting,"An obsolete configuration probe changed the new connection")
asyncCompletions.last!(true); asyncService.queue.sync {}
check(asyncService.status.phase == .connected && asyncGuard.active,"Current async success did not verify the protected connection")
let manualProbeCount = asyncCompletions.count
let manualReply = asyncService.handle(RPCRequest(command:"check",settings:nil,network:nil))
check(manualReply.status.phase == .connecting && manualReply.status.verifiedAt == nil && asyncCompletions.count == manualProbeCount + 1,"Manual check returned a stale success before the asynchronous probe completed")
asyncCompletions.last!(true); asyncService.queue.sync {}
check(asyncService.status.phase == .connected && asyncService.status.verifiedAt != nil,"Manual probe result never completed the new check")
clock += 31; asyncService.tick()
let inFlightCount = asyncCompletions.count
let inFlightReply = asyncService.handle(RPCRequest(command:"check",settings:nil,network:nil))
check(inFlightReply.status.phase == .connecting && inFlightReply.status.verifiedAt == nil && asyncCompletions.count == inFlightCount,"Manual check duplicated an in-flight probe or returned a completed result prematurely")
asyncCompletions.last!(true); asyncService.queue.sync {}
clock += 31; asyncService.tick()
let pendingCount = asyncCompletions.count
for _ in 0..<6 { clock += 5; asyncService.tick() }
check(asyncService.status.phase == .recovering && asyncCompletions.count == pendingCount,"Unanswered async health probe was not timed out")
asyncCompletions.last!(true); asyncService.queue.sync {}
check(asyncService.status.phase == .recovering,"Timed-out health callback revived an obsolete connection")
_ = asyncService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) service checks including nonblocking health, stale callbacks and probe timeout passed")

check(service.status.serviceInstance != nil && service.status.serviceInstance != leaseService.status.serviceInstance,"Helper restart identity was not unique")
let instanceRoundTrip = try JSONDecoder().decode(ServiceStatus.self,from:JSONEncoder().encode(service.status))
check(instanceRoundTrip.serviceInstance == service.status.serviceInstance,"Helper restart identity did not survive IPC coding")
print("\(passed) service checks including helper restart identity passed")

_ = wakeService.handle(RPCRequest(command:"configure",settings:wakeSettings,network:wakeSample("home")))
let wakeStarts = wakeTunnel.starts
elapsedClock += 60; wallClock += 60; wakeService.tick()
check(wakeService.status.phase == .waiting && wakeGuard.active && wakeTunnel.starts == wakeStarts,"Wake grace constructed VPN before the app could report fresh home")
_ = wakeService.handle(RPCRequest(command:"network",settings:nil,network:wakeSample("home")))
check(wakeService.status.phase == .home && !wakeGuard.active && wakeTunnel.starts == wakeStarts,"Fresh post-wake home did not cancel protected grace immediately")
elapsedClock += 60; wallClock += 60; wakeService.tick()
elapsedClock += 4; wallClock += 4; wakeService.tick()
check(wakeService.status.phase == .connected && wakeGuard.active,"Unknown Wi-Fi after wake grace failed to require VPN")
_ = wakeService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) service checks including protected wake grace and unknown-network fallback passed")

// A profile imported under fake-IP DNS used to retain 198.18.x.x forever.
// The helper must heal that cache, scope DNS permission, and re-resolve on reconnect.
let endpointGuard = GuardFake(), endpointTunnel = TunnelFake()
var endpointPhysical = PhysicalNetwork(interface:"en0",gateway:"192.0.2.1",service:"endpoint-test",dnsServers:["192.0.2.53"])
var endpointLookups = 0, failEndpointLookup = false, fakeEndpointReply = false
let endpointService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:endpointGuard,managedTunnel:endpointTunnel,routing:LeaseRoutes(),physical:{endpointPhysical},health:{_ in true},stateDirectory:directory.path,monitoring:false,resolveEndpoint:{ host, physical in
 check(host == "vpn.example" && physical.dnsServers == ["192.0.2.53"],"Endpoint lookup ignored physical DNS")
 check(endpointGuard.active && endpointGuard.endpointDNS == ["1.1.1.1","9.9.9.9"],"Endpoint DNS query escaped the protected lookup scope")
 endpointLookups += 1
 if failEndpointLookup { throw AppError.message("DNS unavailable") }
 return fakeEndpointReply ? "198.18.0.197" : endpointLookups == 1 ? "203.0.113.10" : "203.0.113.20"
})
var poisonedProfile = profile; poisonedProfile.endpointHost = "vpn.example"; poisonedProfile.resolvedIP = "198.18.0.197"
var endpointSettings = Settings(); endpointSettings.mode = .on; endpointSettings.profiles = [poisonedProfile]; endpointSettings.selectedID = poisonedProfile.id
func configureEndpoint() -> RPCResponse { endpointService.handle(RPCRequest(command:"configure",settings:endpointSettings,network:nil)) }
check(configureEndpoint().status.phase == .connected && endpointTunnel.startedEndpoints.last! == "203.0.113.10","Cached fake endpoint was not repaired before tunnel start")
check(endpointGuard.endpointDNS.isEmpty && !endpointGuard.allowedEndpoints.contains(where:Profile.isRoutingFakeIP),"Synthetic endpoint or temporary DNS exception remained in protection")
endpointService.tick(); endpointService.tick()
check(endpointLookups == 1 && endpointTunnel.starts == 1,"Healthy tunnel repeatedly resolved or restarted its endpoint")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
check(configureEndpoint().status.phase == .connected && endpointTunnel.startedEndpoints.last! == "203.0.113.20" && endpointLookups == 2,"Reconnect reused stale endpoint instead of fresh physical DNS")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil)); failEndpointLookup = true; endpointSettings.routing.mode = .rules
check(configureEndpoint().status.phase == .recovering && endpointGuard.active && endpointGuard.endpointDNS.isEmpty,"Failed endpoint DNS left the exception active or unblocked traffic")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
failEndpointLookup = false; fakeEndpointReply = true
check(configureEndpoint().status.phase == .recovering && endpointTunnel.starts == 2 && endpointGuard.endpointDNS.isEmpty,"Synthetic physical DNS response reached the tunnel or left DNS permission open")
check(!endpointGuard.allowedEndpoints.contains(where:Profile.isRoutingFakeIP),"Error cleanup restored the poisoned endpoint into PF")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) service checks including fake-IP endpoint repair, physical DNS scope and fresh reconnect passed")

// Primary is independent of temporary selection and a working reserve.
let primaryGuard = GuardFake(), primaryTunnel = TunnelFake()
var primaryPhysical = PhysicalNetwork(interface:"en0",gateway:"192.0.2.1",service:"primary")
let primaryService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:primaryGuard,managedTunnel:primaryTunnel,routing:LeaseRoutes(),physical:{primaryPhysical},health:{_ in true},stateDirectory:directory.path,monitoring:false)
var mainProfile = profile; mainProfile.id = UUID().uuidString; mainProfile.name = "Main"
var reserveProfile = profile; reserveProfile.id = UUID().uuidString; reserveProfile.name = "Reserve"
var primarySettings = Settings(); primarySettings.profiles = [reserveProfile,mainProfile]; primarySettings.selectedID = reserveProfile.id; primarySettings.primaryID = mainProfile.id; primarySettings.mode = .on; primarySettings.homeSSIDs = ["home"]
func configurePrimary(_ mode:Mode, home:Bool = false) -> RPCResponse {
 primarySettings.mode = mode
 return primaryService.handle(RPCRequest(command:"configure",settings:primarySettings,network:NetworkObservation(available:true,interface:primaryPhysical.interface,ssid:home ? "home" : "external",gateway:primaryPhysical.gateway)))
}
check(configurePrimary(.on).status.profileID == mainProfile.id,"New connection did not start with explicitly chosen primary")
check(configurePrimary(.on).status.profileID == reserveProfile.id,"Manual reserve selection was lost after a primary-first start")
_ = configurePrimary(.off); _ = configurePrimary(.on)
check(primaryService.handle(RPCRequest(command:"next",settings:nil,network:nil)).status.profileID == reserveProfile.id,"Reserve ordering lost primary or next profile")
primaryService.tick(); check(primaryService.status.profileID == reserveProfile.id,"Working reserve was replaced by primary during the same cycle")
_ = configurePrimary(.off)
check(configurePrimary(.on).status.profileID == mainProfile.id,"Off/On cycle resumed a reserve instead of primary")
_ = primaryService.handle(RPCRequest(command:"next",settings:nil,network:nil))
_ = configurePrimary(.auto,home:true)
check(configurePrimary(.on,home:true).status.profileID == mainProfile.id,"Leaving Home resumed a reserve instead of primary")
_ = primaryService.handle(RPCRequest(command:"next",settings:nil,network:nil))
primaryPhysical.gateway = "192.0.2.254"; primaryService.physicalNetworkChanged()
check(primaryService.status.profileID == mainProfile.id,"Physical network change did not begin with primary")
_ = configurePrimary(.off)
print("\(passed) service checks including primary-first connection cycles and stable reserves passed")

// DNS is scoped to the physical network and reused only during rapid switching.
failEndpointLookup = false; fakeEndpointReply = false
check(configureEndpoint().status.phase == .connected,"Endpoint fixture did not reconnect")
let lookupsBeforeSwitch = endpointLookups
var otherEndpointProfile = poisonedProfile; otherEndpointProfile.id = UUID().uuidString; otherEndpointProfile.name = "Same endpoint reserve"
endpointSettings.profiles.append(otherEndpointProfile); endpointSettings.selectedID = otherEndpointProfile.id
check(configureEndpoint().status.profileID == otherEndpointProfile.id && endpointLookups == lookupsBeforeSwitch,"Rapid switch needlessly resolved the same physical endpoint again")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
check(configureEndpoint().status.phase == .connected && endpointLookups == lookupsBeforeSwitch+1,"Off failed to invalidate endpoint cache")

let probeStarted = ContinuousTime.now()
let slowProbeFinished = DispatchSemaphore(value:0)
check(HealthProbe.firstSuccess([{ _ = slowProbeFinished.wait(timeout:.now()+3); return false },{ true }]),"Parallel health lost a successful endpoint")
let probeElapsed = ContinuousTime.now()-probeStarted
slowProbeFinished.signal()
check(probeElapsed < 1,"Healthy fallback waited for a slow first endpoint")
check(!HealthProbe.firstSuccess([{false},{false}]),"Failed health endpoints reported connected")
check(!HealthProbe.firstSuccess([{ Thread.sleep(forTimeInterval:0.1); return true }],timeout:0.01),"Health race ignored overall deadline")
print("\(passed) service checks including scoped endpoint reuse and first-success HTTPS scheduling passed")

let beforeNetworkLookup = endpointLookups
endpointPhysical.gateway = "192.0.2.254"
endpointService.physicalNetworkChanged()
check(endpointLookups == beforeNetworkLookup+1 && endpointService.status.phase == .connected,"Gateway change reused cached Endpoint from another network")
_ = endpointService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
failEndpointLookup = true
var literalReserve = profile; literalReserve.id = UUID().uuidString
endpointSettings.profiles = [poisonedProfile,literalReserve]; endpointSettings.primaryID = poisonedProfile.id; endpointSettings.selectedID = poisonedProfile.id
check(configureEndpoint().status.phase == .recovering && endpointGuard.endpointDNS.isEmpty,"Failed primary DNS did not close the temporary exception")
endpointService.tick()
check(endpointService.status.phase == .connected && endpointService.status.profileID == literalReserve.id,"Failed primary DNS stranded the service instead of trying a reachable reserve")
print("\(passed) service checks including network-scoped cache invalidation and DNS-failure reserve fallback passed")

let offStartupGuard = GuardFake(), offStartupTunnel = TunnelFake()
let offStartupService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:offStartupGuard,managedTunnel:offStartupTunnel,routing:LeaseRoutes(),physical:{primaryPhysical},health:{_ in true},stateDirectory:directory.path,monitoring:false)
var offStartupSettings = primarySettings; offStartupSettings.mode = .off
let offStartupReply = offStartupService.handle(RPCRequest(command:"configure",settings:offStartupSettings,network:nil))
check(offStartupReply.ok && offStartupReply.status.phase == .off && !offStartupGuard.active && offStartupTunnel.starts == 0,"New helper enabled VPN when restored app settings were Off")
print("\(passed) service checks including fresh-helper configuration after an Off-mode update passed")

// Exercise Service -> DNS policy across two asynchronous profile checks. No
// upstream query may run for a protected name until the new profile is verified.
var dnsTrace: [String] = []
let transitionDNS = SecureDNSManager(networking:false,exchangeHTTPS:{ query,_,_,iface in
 dnsTrace.append(iface)
 var response = Array(query); response[2] = 0x81; response[3] = 0x80; response[6] = 0; response[7] = 1
 response += [0xc0,12,0,1,0,1,0,0,0,30,0,4,192,0,2,42]
 return Data(response)
})
let dnsGuard = GuardFake(), dnsTunnel = TunnelFake(), dnsRoutes = LeaseRoutes()
var dnsCompletions: [(Bool) -> Void] = []
let dnsService = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:dnsGuard,managedTunnel:dnsTunnel,routing:dnsRoutes,physical:{leasePhysical},asyncHealth:{ _,_,done in dnsCompletions.append(done) },stateDirectory:directory.path,monitoring:false,dnsController:transitionDNS)
var dnsSettings = Settings(); dnsSettings.mode = .on; dnsSettings.routing.mode = .rules
var secondDNSProfile = profile; secondDNSProfile.id = UUID().uuidString
secondDNSProfile.endpointHost = "203.0.113.30"; secondDNSProfile.resolvedIP = "203.0.113.30"
dnsSettings.profiles = [profile,secondDNSProfile]; dnsSettings.selectedID = profile.id
dnsSettings.routing.rules = [RoutingRule(name:"Private",domains:["private.example"])]
func dnsQuery(_ host: String) -> Data {
 var query = Data([0x12,0x34,1,0,0,1,0,0,0,0,0,0])
 for label in host.split(separator:".") { query.append(UInt8(label.utf8.count)); query.append(contentsOf:label.utf8) }
 query.append(contentsOf:[0,0,1,0,1]); return query
}
func protectedDNSIsBlocked() -> Bool {
 do { _ = try transitionDNS.resolve(dnsQuery("private.example")); return false } catch { return true }
}
_ = dnsService.handle(RPCRequest(command:"configure",settings:dnsSettings,network:nil))
check(protectedDNSIsBlocked() && dnsTrace.isEmpty,"Protected DNS escaped during initial VPN verification")
_ = try transitionDNS.resolve(dnsQuery("public.example"))
check(dnsTrace == [leasePhysical.interface!],"Ordinary DNS did not survive initial VPN verification")
dnsCompletions[0](true); dnsService.queue.sync {}; dnsTrace = []
_ = try transitionDNS.resolve(dnsQuery("private.example"))
check(dnsTrace == ["utun900"],"Verified first profile did not carry protected DNS")
_ = dnsService.handle(RPCRequest(command:"next",settings:nil,network:nil)); dnsTrace = []
check(protectedDNSIsBlocked() && dnsTrace.isEmpty,"Protected DNS escaped between VPN profiles")
_ = try transitionDNS.resolve(dnsQuery("public.example"))
check(dnsTrace == [leasePhysical.interface!],"Ordinary DNS lost direct fallback between profiles")
dnsCompletions[0](true); dnsService.queue.sync {}; dnsTrace = []
check(protectedDNSIsBlocked() && dnsTrace.isEmpty,"An old profile's successful probe reopened protected DNS")
dnsCompletions[1](true); dnsService.queue.sync {}
_ = try transitionDNS.resolve(dnsQuery("private.example"))
check(dnsService.status.profileID == secondDNSProfile.id && dnsTrace == ["utun900"],"Second verified profile did not restore protected DNS")
_ = dnsService.handle(RPCRequest(command:"check",settings:nil,network:nil))
dnsCompletions.last!(false); dnsService.queue.sync {}; dnsTrace = []
check(protectedDNSIsBlocked() && dnsTrace.isEmpty,"Failed VPN health check left protected DNS enabled")
_ = try transitionDNS.resolve(dnsQuery("public.example"))
check(dnsTrace == [leasePhysical.interface!],"Ordinary DNS stopped after VPN health failure")
_ = dnsService.handle(RPCRequest(command:"stop",settings:nil,network:nil))
print("\(passed) service checks including DNS isolation during two-profile failover and stale success callbacks passed")

// A completed round can leave no engine at all (e.g. neither endpoint could
// start). The next round still tries every profile after, not during, backoff.
final class FallibleStartTunnel: ManagedTunnel {
    var running = false, interface: String?, attempts: [String] = [], available = Set<String>()
    func recoverJournal() {}
    func stop() { running = false; interface = nil }
    func start(_ p: Profile, physical: PhysicalNetwork, engine: String) throws {
        attempts.append(p.id)
        guard available.contains(p.id) else { throw AppError.message("Fixture: engine unavailable") }
        running = true; interface = "utun900"
    }
}
do {
    let path = directory.appendingPathComponent("round-retry")
    try FileManager.default.createDirectory(at:path,withIntermediateDirectories:true)
    var time = clock
    let pf = GuardFake(), engine = FallibleStartTunnel()
    let s = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:pf,managedTunnel:engine,routing:LeaseRoutes(),physical:{primaryPhysical},health:{_ in true},stateDirectory:path.path,monitoring:false,now:{time},continuousNow:{time.timeIntervalSince1970})
    var options = Settings(); options.mode = .on; options.profiles = [mainProfile,reserveProfile]; options.primaryID = mainProfile.id
    func advance(_ seconds: Int) { for _ in 0..<seconds { time += 1; s.tick() } }
    _ = s.handle(RPCRequest(command:"configure",settings:options,network:nil)); advance(1)
    let pair = [mainProfile.id,reserveProfile.id]
    check(engine.attempts == pair && pf.active,"First failed startup round did not try both profiles under protection")
    engine.available = [reserveProfile.id]
    advance(29)
    check(engine.attempts == pair && s.status.phase == .recovering && pf.active,"No-engine recovery ignored the timer or disabled protection")
    advance(2)
    check(engine.attempts == pair+pair && s.status.phase == .connected && s.status.profileID == reserveProfile.id && pf.active,"A recovered reserve was starved by retrying the primary on every tick")
}

// Keep the pending retry if cleanup of the previous engine fails. Do not
// create a second engine or claim success until cleanup itself succeeds.
do {
    let path = directory.appendingPathComponent("retry-cleanup")
    try FileManager.default.createDirectory(at:path,withIntermediateDirectories:true)
    var time = clock, isHealthy = false
    let pf = GuardFake(), engine = TunnelFake(), routes = LeaseRoutes()
    let s = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:pf,managedTunnel:engine,routing:routes,physical:{primaryPhysical},health:{_ in isHealthy},stateDirectory:path.path,monitoring:false,now:{time},continuousNow:{time.timeIntervalSince1970})
    var options = Settings(); options.mode = .on; options.profiles = [mainProfile]
    func advance(_ seconds: Int) { for _ in 0..<seconds { time += 1; s.tick() } }
    _ = s.handle(RPCRequest(command:"configure",settings:options,network:nil)); advance(20)
    routes.failStop = true; isHealthy = true; advance(30)
    check(engine.starts == 1 && s.status.phase == .error && s.retryTunnelAfterBackoff && pf.active,"Failed cleanup consumed the retry, restarted the engine, or released protection")
    routes.failStop = false; advance(29)
    check(engine.starts == 1 && s.status.phase != .connected,"Restart or success reported before cleanup retry deadline")
    advance(1)
    check(engine.starts == 2 && s.status.phase == .connected && pf.active,"Successful cleanup retry did not recreate and verify the tunnel")
}

// Only a fully registered, running core is reusable. Stub the two DNS
// operations so no system resolver, route, PF or process is touched here.
do {
    var installs = 0, rollbacks = 0
    var installFails = true, rollbackFails = false
    let core = RoutingCoreManager(protection:GuardFake(),directory:directory.path,installDNS:{
        installs += 1
        if installFails { throw AppError.message("fixture: DNS install") }
    },removeDNS:{
        rollbacks += 1
        if rollbackFails { throw AppError.message("fixture: DNS rollback") }
    })
    do { try core.finishStartup(fingerprint:"config"); check(false,"Failed DNS registration reported success") }
    catch { check(installs == 1 && rollbacks == 1 && core.fingerprint.isEmpty,"Failed DNS registration remained cached or skipped rollback") }
    rollbackFails = true
    do { try core.finishStartup(fingerprint:"config"); check(false,"Failed routing rollback reported success") }
    catch { check(core.fingerprint.isEmpty && error.localizedDescription.contains("fixture: DNS install") && error.localizedDescription.contains("fixture: DNS rollback"),"Rollback obscured the original registration error or cached the failed core") }
    rollbackFails = false; installFails = false
    try core.finishStartup(fingerprint:"config")
    check(installs == 3 && rollbacks == 2 && core.fingerprint == "config","Retry did not really register DNS or commit the completed configuration")
}

do {
    let path = directory.appendingPathComponent("effective-mode")
    try FileManager.default.createDirectory(at:path,withIntermediateDirectories:true)
    let pf = GuardFake()
    var completions: [(Bool) -> Void] = []
    let s = Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:pf,managedTunnel:TunnelFake(),routing:LeaseRoutes(),physical:{primaryPhysical},asyncHealth:{_,_,c in completions.append(c)},stateDirectory:path.path,monitoring:false)
    var options = Settings(); options.mode = .on; options.profiles = [mainProfile]
    _ = s.handle(RPCRequest(command:"configure",settings:options,network:nil))
    check(s.status.routingMode == nil,"Unverified full tunnel advertised an effective routing mode")
    completions.last!(true); s.queue.sync {}
    check(s.status.routingMode == .all && pf.active,"Verified full tunnel did not advertise its effective routing mode")
    options.routing.mode = .rules
    _ = s.handle(RPCRequest(command:"configure",settings:options,network:nil))
    check(s.status.routingMode == nil,"Pending switch to rules advertised either old or desired mode")
    completions.last!(false); s.queue.sync {}
    check(s.status.routingMode == nil && pf.active,"Failed health check claimed an effective rules mode")
    _ = s.handle(RPCRequest(command:"check",settings:nil,network:nil)); completions.last!(true); s.queue.sync {}
    check(s.status.routingMode == .rules,"Successfully applied and verified rules mode was missing")
    _ = s.handle(RPCRequest(command:"stop",settings:nil,network:nil))
    check(s.status.routingMode == nil,"Stopped service retained an effective routing mode")
}
print("\(passed) service checks including restart rounds, DNS registration rollback and effective routing mode passed")

// Real atomic-file failure in a temporary state directory and fake PF. No
// injected errno can accidentally allow a real network or privileged action.
do {
    let path = directory.appendingPathComponent("guard-persistence")
    let journal = path.appendingPathComponent("guard.json")
    try FileManager.default.createDirectory(at:journal,withIntermediateDirectories:true)
    let pf = GuardFake(), engine = TunnelFake()
    func newService(_ pf: GuardFake, _ engine: TunnelFake) -> Service {
        Service(Installation(uid:501,cdhashes:[],engine:"unused"),protection:pf,managedTunnel:engine,routing:LeaseRoutes(),physical:{primaryPhysical},health:{_ in true},stateDirectory:path.path,monitoring:false)
    }
    let s = newService(pf,engine)
    check(s.status.guardPersistenceError != nil && pf.token == nil,"Unreadable guard record was reported as restored or acquired a guessed token")
    var cfg = Settings(); cfg.mode = .on; cfg.profiles = [mainProfile]
    _ = s.handle(RPCRequest(command:"configure",settings:cfg,network:nil))
    check(s.status.phase == .connected && s.status.guardActive && s.status.guardPersistenceError != nil,"Disk failure hid degraded persistence or disabled live PF protection")
    try FileManager.default.removeItem(at:journal); s.tick()
    let saved = try JSONDecoder().decode(SavedGuard.self,from:Data(contentsOf:journal))
    check(saved == SavedGuard(required:true,token:pf.token) && s.status.guardPersistenceError == nil,"A previously failed guard write was cached instead of retried")
    let first = try FileManager.default.attributesOfItem(atPath:journal.path)[.systemFileNumber] as? NSNumber
    s.tick()
    let second = try FileManager.default.attributesOfItem(atPath:journal.path)[.systemFileNumber] as? NSNumber
    check(first != nil && first == second,"An unchanged healthy tick rewrote the guard journal")
    let restoredPF = GuardFake(), restored = newService(restoredPF,TunnelFake())
    check(restored.guardRequired && restoredPF.active && restoredPF.token == pf.token && restored.status.guardPersistenceError == nil,"Restart did not restore the successfully persisted required state and token")
    try FileManager.default.removeItem(at:journal)
    try FileManager.default.createDirectory(at:journal,withIntermediateDirectories:true)
    let stopped = s.handle(RPCRequest(command:"stop",settings:nil,network:nil))
    check(stopped.ok && stopped.status.phase == .off && !pf.active && !engine.running && stopped.status.guardPersistenceError != nil,"Journal failure blocked Off or hid its outstanding disk error")
    let recovered = s.handle(RPCRequest(command:"recover",settings:nil,network:nil))
    check(recovered.ok && !pf.active && recovered.status.guardPersistenceError != nil,"Disk failure blocked emergency release or silently dismissed the warning")
    try FileManager.default.removeItem(at:journal); s.tick()
    let cleared = try JSONDecoder().decode(SavedGuard.self,from:Data(contentsOf:journal))
    check(cleared == SavedGuard(required:false,token:nil) && s.status.guardPersistenceError == nil,"Clean Off did not retry persistence without another network change")
}
print("\(passed) service checks including honest guard-journal degradation and retry passed")
