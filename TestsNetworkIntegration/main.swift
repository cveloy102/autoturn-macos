import Foundation
import CoreLocation

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ why: String) {
    guard value() else { fatalError("SYNTHETIC FAILURE: " + why) }; checks += 1
}
func wait(_ why: String, _ predicate: () -> Bool) {
    let end = Date().addingTimeInterval(10)
    while !predicate() && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    check(predicate(), why)
}
func same(_ a:String?,_ b:String?) -> Bool { Policy.sameSSID(a,b) }
final class FakeGuard: TrafficProtection {
    var active = false; var token: String?; var removes = 0
    func restoreToken(_ value: String?) { token = value }
    func apply(tunnel: String?, profile: Profile?) throws { active = true; token = "42" }
    func remove() throws { active = false; token = nil; removes += 1 }
}
final class FakeTunnel: ManagedTunnel {
    var running = false; var interface: String?; var attempts: [String] = []
    let guardPF: FakeGuard; var available: Set<String>?
    init(_ guardPF: FakeGuard) { self.guardPF = guardPF }
    func recoverJournal() {}
    func start(_ p: Profile, physical: PhysicalNetwork, engine: String) throws {
        precondition(guardPF.active, "VPN start before fake guard")
        attempts.append(p.id)
        if let available = available, !available.contains(p.id) { throw AppError.message("fixture engine failure") }
        running = true; interface = "utun999"
    }
    func stop() { running = false; interface = nil }
}
final class FakeDomain: DomainRouting {
    func configure(_ settings:RoutingSettings,physical:PhysicalNetwork) throws {}
    func stop() {}
    func recoverJournal() {}
}
final class Gate {
    private let lock = NSLock()
    private var arm = false
    let entered = DispatchSemaphore(value:0), release = DispatchSemaphore(value:0)
    func holdNext() { lock.lock(); arm = true; lock.unlock() }
    func pauseIfArmed() {
        lock.lock(); let pause = arm; arm = false; lock.unlock()
        if pause { entered.signal(); precondition(release.wait(timeout: .now()+12) == .success) }
    }
}
final class Sampler {
    private let lock = NSLock()
    private var name: String?
    let gate = Gate()
    init(_ name: String?) { self.name = name }
    func set(_ newName: String?) { lock.lock(); name = newName; lock.unlock() }
    func sample() -> NetworkObservation {
        lock.lock(); let copy = name; lock.unlock()
        let result = NetworkObservation(available:true,interface:"en0",ssid:copy,gateway:"192.0.2.1",sampledAt:Date(),sampledContinuouslyAt:ContinuousTime.now())
        gate.pauseIfArmed()
        return result
    }
}
let base = FileManager.default.temporaryDirectory.appendingPathComponent("autoturn-network-integration-" + UUID().uuidString)
try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:base) }
let state = base.path
let home = " Home, Café "
let lookalike = " Home, Cafe\u{301} "
let guardPF = FakeGuard(), engine = FakeTunnel(guardPF)
let physical = PhysicalNetwork(interface:"en0",gateway:"192.0.2.1",service:"fixture")
let service = Service(Installation(uid:501,cdhashes:[],engine:"fake"),protection:guardPF,managedTunnel:engine,routing:FakeDomain(),physical:{physical},health:{_ in true},stateDirectory:state,monitoring:false)
let key = Data(repeating:7,count:32).base64EncodedString()
func profile(_ name:String,_ ip:String) throws -> Profile {
    try Profile.parse("[Interface]\nPrivateKey=\(key)\nAddress=10.6.1.5/32\nDNS=192.0.2.53\n[Peer]\nPublicKey=\(key)\nEndpoint=\(ip):40000\nAllowedIPs=0.0.0.0/0\n",name:name)
}
let main = try profile("fixture-A","198.51.100.10")
let backup = try profile("fixture-B","198.51.100.11")
var settings = Settings(); settings.mode = .auto; settings.homeSSIDs = [home]
settings.profiles = [main,backup]; settings.primaryID = main.id
let transportGate = Gate()
let client = ServiceClient(transport:{ value in
    transportGate.pauseIfArmed()
    let received = try JSONDecoder().decode(RPCRequest.self,from:JSONEncoder().encode(value))
    let response = service.queue.sync { service.handle(received) }
    return try JSONDecoder().decode(RPCResponse.self,from:JSONEncoder().encode(response))
})
let sampler = Sampler(home)
let observer = NetworkObserver(sampling:sampler.sample,monitoring:false)
var sampled:[NetworkObservation] = [], replies:[(NetworkObservation?,ServiceStatus)] = []
func send(_ command:String,_ value:Settings? = nil,_ network:NetworkObservation? = nil) {
    client.send(RPCRequest(command:command,settings:value,network:network)) { result in
        let reply = try! result.get()
        precondition(reply.ok,"Unexpected \(command): \(reply.status.message)")
        replies.append((network,reply.status))
    }
}
observer.changed = { value in sampled.append(value); send("network",nil,value) }
observer.report()
wait("Initial trusted native sample") { sampled.count == 1 && replies.count == 1 }
let original = sampled[0]
send("configure",settings,original)
wait("Configure recognized complete SSID bytes") { replies.last?.1.phase == .home }
check(!guardPF.active && engine.attempts.isEmpty,"No fake VPN at home")
check(home == lookalike && !same(home,lookalike),"Fixture actually distinguishes Unicode-equivalent byte sequences")
check(Policy.isHome(home,homes:[home]) && !Policy.isHome(lookalike,homes:[home]),"Exact SSID trust")
sampler.set(nil)
observer.report()
wait("Routine missing SSID sampled") { sampled.count == 2 && replies.count == 3 }
check(replies.last?.1.phase == .home && !guardPF.active,"Routine missing SSID should maintain only the short existing lease")

// All reads, PF, engine, transport and health dependencies are injected.
// Entire Observer → RPC client mailbox → JSON → helper state machine, with
// a slow native read AND blocked IPC, same interface and gateway.
sampler.set(home); sampler.gate.holdNext(); observer.report()
check(sampler.gate.entered.wait(timeout:.now()+12) == .success,"In-flight old home read started")
transportGate.holdNext(); send("status")
check(transportGate.entered.wait(timeout:.now()+12) == .success,"IPC stall started")
sampler.set(nil)
observer.ssidDidChangeForWiFiInterface(withName:"en0")
wait("Real callback path emitted synthetic revocation") { sampled.count == 3 }
check(sampled.last?.invalidatesSSIDTrust == true && observer.snapshot().ssid == nil,"Revocation immediately clears observer home")
sampler.gate.release.signal()
wait("Resampled unknown network without publishing old home") { sampled.count == 4 }
check(!sampled[2].available && sampled[3].ssid == nil && sampled[3].available,"Old generation rejected after physical event")
let before = replies.count
transportGate.release.signal()
wait("Unknown sample and its revocation both reach helper") { replies.count >= before+3 }
let barrier = replies[before...].first { $0.0?.invalidatesSSIDTrust == true }
check(barrier?.1.phase == .connected && barrier?.1.guardActive == true,"Explicit revocation must fail closed even with same subnet")
check(replies.last?.1.phase == .connected && guardPF.active && engine.running,"Fresh nil SSID did not restore old home")
check(service.queue.sync { service.confirmedNetwork == nil },"Helper revoked trusted SSID cache")
send("network",nil,original)
wait("Stale original delivered") { replies.last?.0?.sampledContinuouslyAt == original.sampledContinuouslyAt }
check(replies.last?.1.phase == .connected && guardPF.active,"Out-of-order stale home must not reopen direct access")
sampler.set(lookalike); observer.report()
wait("Lookalike received") { same(replies.last?.0?.ssid,lookalike) }
check(replies.last?.1.phase == .connected && guardPF.active,"Canonically-equivalent different SSID is outside")
sampler.set(home); observer.report()
wait("True home received") { same(replies.last?.0?.ssid,home) }
check(replies.last?.1.phase == .home && !guardPF.active && !engine.running,"True home restored direct access")

// Rapid changes queue while the transport is stalled; the final sample wins
// without dropping the revocation.
transportGate.holdNext(); send("status")
check(transportGate.entered.wait(timeout:.now()+12) == .success,"Second IPC stall started")
let count = sampled.count
for i in 0..<32 { sampler.set(i%2 == 0 ? lookalike : nil); observer.networkChanged() }
sampler.set(home); observer.networkChanged()
wait("Newest native home sample") { sampled.count >= count+34 && same(sampled.last?.ssid,home) }
let start = replies.count
transportGate.release.signal()
wait("Coalesced final generation") { replies.count >= start+3 && same(replies.last?.0?.ssid,home) }
let recovered = Array(replies[start...])
check(recovered.filter({$0.0?.invalidatesSSIDTrust == true}).count == 1,"Rapid revocations did not coalesce safely")
check(recovered.contains(where:{$0.0?.invalidatesSSIDTrust == true && $0.1.guardActive}),"Rapid revocation failed to protect before reporting latest home")
check(recovered.last?.1.phase == .home && !guardPF.active,"Rapid final home not restored")

sampler.set(nil); observer.locationManager(CLLocationManager(),didChangeAuthorization:.denied) // synthetic delegate invocation, not an OS permission request
wait("Permission-loss analogue reaches helper") { replies.last?.0?.available == true && replies.last?.0?.ssid == nil && replies.last?.1.phase == .connected }
check(guardPF.active && engine.running,"Unknown SSID after permission-loss analogue must not be trusted")
send("stop"); sampler.set(lookalike); observer.networkChanged()
wait("Stop followed by new observation") { replies.last?.1.phase == .off && same(replies.last?.0?.ssid,lookalike) }
check(!guardPF.active && !engine.running,"Explicit Stop survived delayed network changes")
print("\(checks) integrated network checks passed: Observer→ServiceClient→JSON→Service, exact SSID, simultaneous stalls, stale samples, rapid events, synthetic permissions loss and Stop")
